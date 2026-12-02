import SwiftUI

struct ContentView: View {
    @StateObject private var model = LightModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var customColor = RGBColor.ufoGreen.displayColor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                VStack(alignment: .leading, spacing: 12) {
                    Text("A LITTLE SPACE, JUST FOR YOU").font(.caption2.monospaced()).tracking(1.8).foregroundStyle(OrbitTheme.lime)
                    Text("가까이 오면,\n당신의 우주가 켜져요.")
                        .font(.system(.largeTitle, design: .default, weight: .medium)).tracking(-1.2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("작은 움직임에 반응하는 나만의 UFO 조명.")
                        .font(.subheadline).foregroundStyle(OrbitTheme.muted)
                }.padding(.vertical, 10)

                UFOScene(state: model.state, stale: !model.isDemo && !model.isOnline)
                modeCard
                brightnessCard
                colorCard
                timerCard
                if model.isDemo { playground }
                Text(model.message).font(.caption).foregroundStyle(OrbitTheme.muted)
                    .frame(maxWidth: .infinity).multilineTextAlignment(.center)
                    .accessibilityIdentifier("connectionMessage")
                HStack {
                    Text("DESIGNED TO WELCOME YOU.")
                    Spacer()
                    Text("ESP32-C6")
                }.font(.caption2.monospaced()).foregroundStyle(OrbitTheme.muted)
                    .padding(.top, 18)
            }
            .frame(maxWidth: 600)
            .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(OrbitTheme.background)
        .tint(OrbitTheme.lime)
        .task { await model.run() }
        .onChange(of: scenePhase) { _, phase in model.setActive(phase == .active) }
        .onChange(of: model.state.color) { _, color in customColor = color.displayColor }
        .sheet(isPresented: $model.showConnection) { connectionSheet }
    }

    private var header: some View {
        VStack(spacing: 20) {
            HStack {
                HStack(spacing: 9) {
                    Image(systemName: "circle.lefthalf.filled").rotationEffect(.degrees(-30)).foregroundStyle(OrbitTheme.lime)
                    Text("ufo-light").tracking(-1)
                }.font(.title2.weight(.semibold)).accessibilityElement(children: .combine)
                Spacer()
                Button { model.showConnection = true } label: {
                    HStack(spacing: 5) {
                        if model.busy { ProgressView().controlSize(.mini) }
                        Text(model.connectionTitle)
                        Image(systemName: "antenna.radiowaves.left.and.right")
                    }.font(.caption).padding(.horizontal, 12).padding(.vertical, 10)
                        .overlay(Capsule().stroke(OrbitTheme.lime.opacity(0.35)))
                }.buttonStyle(.plain).foregroundStyle(OrbitTheme.lime)
                    .accessibilityLabel("보드 연결 설정, \(model.connectionTitle)")
            }
            Rectangle().fill(OrbitTheme.line).frame(height: 1)
        }
    }

    private var modeCard: some View {
        ControlCard(title: "컨트롤 모드", label: "01 / MODE") {
            HStack(spacing: 8) {
                ForEach(LightMode.allCases, id: \.self) { mode in
                    ChoiceButton(selected: model.state.mode == mode) {
                        Task { await model.send(LightPatch(mode: mode)) }
                    } label: {
                        Label(mode.title, systemImage: mode.symbol).font(.subheadline.weight(.medium))
                    }.disabled(!model.canControl)
                }
            }
            Text(model.state.mode == .auto ? "40cm 이내 접근하면 조명이 자동으로 켜져요." : "거리와 관계없이 원하는 순간에 켜고 끄세요.")
                .font(.caption).foregroundStyle(OrbitTheme.muted)
            Divider().overlay(OrbitTheme.line)
            Toggle(isOn: Binding(get: { model.state.ledOn }, set: { on in
                Task { await model.send(LightPatch(ledOn: on)) }
            })) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("조명 전원").font(.subheadline.weight(.medium))
                    Text(model.state.mode == .auto ? "자동 모드가 전원을 관리하고 있어요." : "스위치로 조명을 켜고 끄세요.")
                        .font(.caption).foregroundStyle(OrbitTheme.muted)
                }
            }.disabled(model.state.mode == .auto || !model.canControl)
                .accessibilityIdentifier("powerToggle")
        }
    }

    private var brightnessCard: some View {
        ControlCard(title: "빛의 밝기", label: "02 / BRIGHTNESS") {
            HStack(spacing: 8) {
                ForEach(Brightness.allCases, id: \.self) { brightness in
                    ChoiceButton(selected: model.state.brightness == brightness) {
                        Task { await model.send(LightPatch(brightness: brightness)) }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: brightness == .low ? "sun.min" : "sun.max")
                                .font(.title3).opacity(brightness == .low ? 0.55 : 1)
                            Text(brightness.title).font(.subheadline)
                            Text(brightness.rawValue.uppercased()).font(.system(size: 9, design: .monospaced)).opacity(0.65)
                        }.padding(.vertical, 14)
                    }.disabled(!model.canControl)
                }
            }
        }
    }

    private var colorCard: some View {
        ControlCard(title: "조명 색상", label: "03 / COLOR") {
            if model.state.mode == .auto {
                Label {
                    Text("자동 모드는 UFO 초록색으로 켜져요.").font(.subheadline)
                } icon: {
                    Circle().fill(RGBColor.ufoGreen.displayColor).frame(width: 24, height: 24)
                }
            } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 12) {
                ForEach(RGBColor.presets, id: \.name) { preset in
                    let selected = model.state.color == preset.value
                    Button {
                        Task { await model.send(LightPatch(color: preset.value)) }
                    } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                Circle().fill(preset.value.displayColor).frame(width: 33, height: 33)
                                if selected {
                                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.8), radius: 1)
                                }
                            }
                            .frame(height: 48)
                            .overlay(Circle().stroke(selected ? .white : .clear, lineWidth: 1.5).frame(width: 42, height: 42))
                            Text(preset.name).font(.caption).foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canControl)
                    .accessibilityLabel("\(preset.name) 조명")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack(spacing: 16) {
                ColorPicker("원하는 색", selection: $customColor, supportsOpacity: false)
                    .font(.subheadline)
                Button("적용") {
                    if let color = RGBColor(displayColor: customColor) {
                        Task { await model.send(LightPatch(color: color)) }
                    }
                }.buttonStyle(.bordered).disabled(!model.canControl)
            }.disabled(!model.canControl)
            }
            HStack {
                Text(model.state.mode == .auto ? "자동 모드 고정 색상" : "선택한 색으로 켜져요").font(.caption)
                Spacer()
                Text(model.state.color.hex).font(.caption.monospaced())
                    .accessibilityLabel("선택 색상 \(model.state.color.hex)")
            }.foregroundStyle(OrbitTheme.muted)
            Text("R \(model.state.color.r) · G \(model.state.color.g) · B \(model.state.color.b)")
                .font(.caption.monospaced()).foregroundStyle(OrbitTheme.muted)
        }
    }

    private var timerCard: some View {
        ControlCard(title: "자동 소등", label: "04 / TIMER") {
            Text("마지막 접근 감지 후 조명을 유지할 시간")
                .font(.caption).foregroundStyle(OrbitTheme.muted)
            HStack(spacing: 8) {
                ForEach([10, 30, 60], id: \.self) { seconds in
                    ChoiceButton(selected: model.state.autoOffSeconds == seconds) {
                        Task { await model.send(LightPatch(autoOffSeconds: seconds)) }
                    } label: {
                        Text("\(seconds) 초").font(.title3.monospacedDigit())
                    }.disabled(model.state.mode == .manual || !model.canControl)
                }
            }
            HStack {
                Text(timerCaption).font(.caption).foregroundStyle(OrbitTheme.muted)
                Spacer()
                Text(model.state.mode == .auto && model.state.ledOn ? "\(model.state.remainingSeconds)s" : "—")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(OrbitTheme.lime)
                    .accessibilityIdentifier("remainingTime")
            }
        }
    }

    private var timerCaption: String {
        if model.state.mode == .manual { return "자동 모드에서 적용돼요" }
        if !model.state.ledOn { return "다음 접근을 기다리고 있어요" }
        return model.state.isNear ? "접근 감지 중 · 소등 시간 갱신" : "자동으로 꺼지기까지"
    }

    private var playground: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("PLAYGROUND").font(.caption2.monospaced()).tracking(2).foregroundStyle(OrbitTheme.lime)
            Text("살짝 가까이 와볼까요?").font(.headline)
            Text("슬라이더로 거리를 바꿔 조명의 반응을 확인해 보세요.")
                .font(.caption).foregroundStyle(OrbitTheme.muted)
            HStack {
                Text("가상 접근 거리")
                Spacer()
                Text("\(Int(model.state.distanceCm ?? 100)) cm").monospacedDigit().foregroundStyle(OrbitTheme.lime)
            }.font(.subheadline)
            Slider(value: Binding(get: { model.state.distanceCm ?? 100 }, set: { model.setDistance($0) }), in: 5...150, step: 1)
                .accessibilityLabel("가상 접근 거리")
                .accessibilityValue("\(Int(model.state.distanceCm ?? 100)) 센티미터")
            HStack {
                Text("5 cm")
                Spacer()
                Text("감지 기준 40 cm")
                Spacer()
                Text("150 cm")
            }.font(.caption2).foregroundStyle(OrbitTheme.muted)
        }
        .padding(22)
        .background(OrbitTheme.lime.opacity(0.025), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(OrbitTheme.lime.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }

    private var connectionSheet: some View {
        NavigationStack {
            Form {
                Section("Bluetooth LE") {
                    Button {
                        if model.scanning { model.stopScan() } else { model.startScan() }
                    } label: {
                        HStack {
                            Text(model.scanning ? "검색 중지" : "주변 조명 검색")
                            Spacer()
                            if model.scanning || model.connecting { ProgressView() }
                        }
                    }.disabled(model.busy || model.connecting || model.isOnline)
                    if model.isOnline {
                        Button("조명 연결 해제") { model.disconnect() }.disabled(model.busy)
                    }
                }
                if !model.isOnline && !model.devices.isEmpty {
                    Section("발견한 조명") {
                        ForEach(model.devices) { device in
                            Button { model.connect(to: device.id) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(device.name)
                                        Text(String(device.id.uuidString.prefix(8))).font(.caption.monospaced()).foregroundStyle(OrbitTheme.muted)
                                    }
                                    Spacer()
                                    Text("\(device.rssi) dBm").font(.caption.monospaced()).foregroundStyle(OrbitTheme.muted)
                                }
                            }.disabled(model.busy || model.connecting)
                        }
                    }
                }
                Section {
                    Text("보드에 BLE 펌웨어를 업로드한 뒤 조명을 검색해 주세요. iPhone의 Bluetooth가 켜져 있어야 하며, 접근 권한 요청이 나오면 허용해 주세요.")
                    Text("Wi-Fi 변경이나 IP 입력은 필요 없어요. 앱 연결이 끊겨도 보드의 센서 자동 제어는 계속 동작합니다. BLE 연결은 실제 iPhone에서 확인해 주세요.")
                }.font(.subheadline).foregroundStyle(OrbitTheme.muted)
                Section {
                    Text(model.message).font(.subheadline)
                    if !model.isDemo {
                        Button("데모로 돌아가기") { model.returnToDemo() }.disabled(model.busy)
                    }
                }
            }
            .navigationTitle("보드 연결").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { model.showConnection = false } } }
            .tint(OrbitTheme.lime)
        }.presentationDragIndicator(.visible)
    }
}

#Preview { ContentView().preferredColorScheme(.dark) }
