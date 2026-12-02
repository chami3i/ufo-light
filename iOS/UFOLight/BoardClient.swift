import Foundation
@preconcurrency import CoreBluetooth

struct DiscoveredBoard: Identifiable {
    let id: UUID
    let name: String
    let rssi: Int
}

@MainActor
final class BoardClient: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    var onState: ((LightState) -> Void)?
    var onStatus: ((_ ready: Bool, _ scanning: Bool, _ connecting: Bool, _ message: String) -> Void)?
    var onDevices: (([DiscoveredBoard]) -> Void)?
    private(set) var isReady = false
    private var central: CBCentralManager?
    private var discovered: [UUID: CBPeripheral] = [:]
    private var boards: [DiscoveredBoard] = []
    private var peripheral: CBPeripheral?
    private var commandCharacteristic: CBCharacteristic?
    private var stateCharacteristic: CBCharacteristic?
    private var report: BLEReport?
    private var subscribed = false
    private var connecting = false
    private var requestedScan = false
    private var scanTimer: Task<Void, Never>?
    private var connectionTimer: Task<Void, Never>?
    private var commandTimer: Task<Void, Never>?
    private var lastReceived: TimeInterval = 0
    private var lastSequence: UInt16 = 0
    private var pending: (id: UInt16, continuation: CheckedContinuation<LightState, Error>)?
    private let serviceID = CBUUID(string: BLEWire.service)
    private let commandID = CBUUID(string: BLEWire.command)
    private let stateID = CBUUID(string: BLEWire.state)

    private func emit(_ message: String) {
        onStatus?(isReady, central?.isScanning ?? false, connecting, message)
    }
    func startScan() {
        guard peripheral == nil else { emit("현재 조명의 연결을 먼저 해제해 주세요."); return }
        boards.removeAll(); discovered.removeAll(); onDevices?([]); requestedScan = true
        if central == nil {
            // Ask for Bluetooth only after the user starts discovery, not during demo.
            central = CBCentralManager(delegate: self, queue: .main)
            emit("Bluetooth를 준비하고 있어요.")
        } else if central?.state == .poweredOn { scan() }
        else { explainBluetoothState() }
    }
    private func scan() {
        guard requestedScan, let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: [serviceID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        emit("주변의 ufo-light를 찾고 있어요.")
        scanTimer?.cancel()
        scanTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            guard let self else { return }
            self.central?.stopScan(); self.requestedScan = false
            self.emit(self.boards.isEmpty ? "조명을 찾지 못했어요. BLE 펌웨어 업로드와 전원을 확인하고 다시 검색해 주세요." : "연결할 조명을 선택해 주세요.")
        }
    }
    func stopScan() {
        requestedScan = false; scanTimer?.cancel(); central?.stopScan()
        emit(isReady ? "BLE 연결됨 · 실제 조명 상태를 표시합니다." : "검색을 멈췄어요.")
    }
    func connect(to id: UUID) {
        guard peripheral == nil, let target = discovered[id], let central, central.state == .poweredOn else { return }
        guard target.state == .disconnected else { emit("이전 연결을 정리하고 있어요. 잠시 후 다시 선택해 주세요."); return }
        stopScan(); peripheral = target; target.delegate = self; connecting = true
        emit("조명에 연결하고 있어요."); central.connect(target)
        connectionTimer?.cancel()
        connectionTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            self?.reset("연결 시간이 초과됐어요. 보드를 가까이 두고 다시 검색해 주세요.", cancel: true)
        }
    }
    func disconnect() {
        requestedScan = false; scanTimer?.cancel(); central?.stopScan()
        reset("연결을 해제했어요. 보드의 센서 제어는 계속 동작합니다.", cancel: true)
    }
    private func reset(_ message: String, cancel: Bool) {
        let old = peripheral; old?.delegate = nil
        peripheral = nil; commandCharacteristic = nil; stateCharacteristic = nil
        report = nil; subscribed = false; isReady = false; connecting = false
        scanTimer?.cancel(); connectionTimer?.cancel(); failPending(BLEWireError.disconnected)
        if cancel, let old { central?.cancelPeripheralConnection(old) }
        emit(message)
    }
    func write(_ patch: LightPatch) async throws -> LightState {
        guard isReady, let peripheral, let characteristic = commandCharacteristic else { throw BLEWireError.disconnected }
        guard pending == nil else { throw BLEWireError.busy }
        lastSequence = lastSequence == .max ? 1 : lastSequence + 1
        let id = lastSequence
        let packet = try BLEWire.encode(patch, sequence: id)
        return try await withCheckedThrowingContinuation { continuation in
            pending = (id, continuation)
            commandTimer = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                self?.failPending(BLEWireError.timeout); self?.refresh()
            }
            peripheral.writeValue(packet, for: characteristic, type: .withResponse)
        }
    }
    private func failPending(_ error: Error) {
        commandTimer?.cancel(); commandTimer = nil
        let old = pending; pending = nil; old?.continuation.resume(throwing: error)
    }
    func refresh() {
        if let peripheral, let stateCharacteristic, peripheral.state == .connected {
            lastReceived = ProcessInfo.processInfo.systemUptime
            peripheral.readValue(for: stateCharacteristic)
        }
    }
    func checkFreshness() {
        if isReady && ProcessInfo.processInfo.systemUptime - lastReceived > 6 {
            reset("보드 상태 수신이 멈췄어요. 마지막 상태를 표시합니다. 다시 검색해 연결해 주세요.", cancel: true)
        }
    }
    private func explainBluetoothState() {
        switch central?.state {
        case .poweredOn: if requestedScan { scan() }
        case .poweredOff: reset("iPhone의 Bluetooth를 켜 주세요.", cancel: false)
        case .unauthorized: reset("설정에서 ufo-light의 Bluetooth 접근을 허용해 주세요.", cancel: false)
        case .unsupported: reset("이 기기에서는 BLE를 사용할 수 없어요. 실제 iPhone에서 실행해 주세요.", cancel: false)
        case .resetting: reset("Bluetooth가 재시작되고 있어요. 잠시 후 다시 검색해 주세요.", cancel: false)
        default: emit("Bluetooth를 준비하고 있어요.")
        }
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) { explainBluetoothState() }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard discovered[peripheral.identifier] == nil else { return }
        discovered[peripheral.identifier] = peripheral
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "ufo-light"
        boards.append(DiscoveredBoard(id: peripheral.identifier, name: name, rssi: RSSI.intValue))
        boards.sort { $0.rssi > $1.rssi }; onDevices?(boards)
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        peripheral.discoverServices([serviceID]); emit("조명의 제어 서비스를 확인하고 있어요.")
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        reset("연결 실패: \(error?.localizedDescription ?? "보드 전원과 거리를 확인해 주세요.")", cancel: false)
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        reset("조명 연결이 끊겼어요. 마지막 상태를 표시합니다. 다시 검색해 주세요.", cancel: false)
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == serviceID }) else {
            reset("UFO BLE 서비스를 찾지 못했어요. 펌웨어를 확인해 주세요.", cancel: true); return
        }
        peripheral.discoverCharacteristics([commandID, stateID], for: service)
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard error == nil,
              let command = service.characteristics?.first(where: { $0.uuid == commandID }),
              let state = service.characteristics?.first(where: { $0.uuid == stateID }),
              command.properties.contains(.write), state.properties.contains(.notify), state.properties.contains(.read) else {
            reset("호환되는 BLE 특성이 없어요. 펌웨어를 확인해 주세요.", cancel: true); return
        }
        commandCharacteristic = command; stateCharacteristic = state
        peripheral.setNotifyValue(true, for: state); peripheral.readValue(for: state)
    }
    private func considerReady() {
        if !isReady && subscribed && report != nil && commandCharacteristic != nil {
            isReady = true; connecting = false; connectionTimer?.cancel()
            emit("BLE 연결됨 · 실제 조명 상태를 표시합니다.")
        }
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral, characteristic === stateCharacteristic else { return }
        guard error == nil, characteristic.isNotifying else {
            reset("상태 알림을 구독하지 못했어요. 다시 연결해 주세요.", cancel: true); return
        }
        subscribed = true; considerReady()
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral, characteristic === stateCharacteristic else { return }
        do {
            if let error { throw error }
            guard let data = characteristic.value else { throw BLEWireError.invalidPacket }
            let received = try BLEWire.decode(data)
            // Establish a baseline once per connection; never reuse an ID after a timeout.
            if report == nil { lastSequence = received.acknowledged }
            report = received; lastReceived = ProcessInfo.processInfo.systemUptime
            onState?(received.state)
            if let waiting = pending, received.acknowledged == waiting.id {
                pending = nil; commandTimer?.cancel(); commandTimer = nil
                if received.result == 1 { waiting.continuation.resume(returning: received.state) }
                else { waiting.continuation.resume(throwing: BLEWireError.rejected) }
            }
            considerReady()
        } catch { reset("상태 수신 실패: \(error.localizedDescription)", cancel: true) }
    }
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if peripheral === self.peripheral, characteristic === commandCharacteristic, let error { failPending(error) }
        // ATT success means queued, not applied. Wait for the application-level ACK.
    }
}
