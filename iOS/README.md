# ufo-light · SwiftUI + Bluetooth LE

iOS 17 이상 iPhone/iPad용 네이티브 앱입니다. CoreBluetooth로 ESP32-C6를 검색·연결합니다. Wi-Fi 변경, IP 주소 입력, 웹 서버, 외부 라이브러리가 필요하지 않습니다.

## 실행과 연결

1. `UFOLight.xcodeproj`를 Xcode로 엽니다.
2. `UFOLight` 스킴과 실제 iPhone을 선택합니다. `Signing & Capabilities`의 Team은 본인 계정을 사용합니다.
3. Run (`⌘R`)으로 설치합니다. 시작은 데모 모드이며 Bluetooth 권한은 아직 요청하지 않습니다.
4. 화면 상단 `데모 모드` 배지 → `주변 조명 검색`을 누르고 Bluetooth 접근을 허용합니다.
5. 발견한 `ufo-light`를 선택합니다. 서비스 확인, 상태 알림 구독과 첫 상태 수신이 끝나면 `BLE 연결됨`으로 표시합니다.

보드에는 새 BLE 펌웨어가 먼저 업로드되어 있어야 합니다. 보드 로그의 `ufo_ble: Advertising as ufo-light`를 확인하세요. 시스템 Bluetooth 설정에서 먼저 페어링하는 방식이 아니라 앱 안에서 직접 연결합니다.

시뮬레이터에서는 UI/데모/코덱 테스트를 실행할 수 있습니다. 실제 BLE 발견과 통신 검증은 물리 iPhone에서 진행합니다. Bluetooth 권한을 거부했다면 iOS 설정의 앱 권한에서 허용한 뒤 다시 검색합니다.

## 기능

- Auto / Manual, 수동 전원, 밝기 Low/Medium/High(30/65/100%).
- Auto 색은 처음의 UFO 초록 `#00FF64`로 고정되고 색 선택기를 숨깁니다. Manual에서 선택한 색은 Auto 전환 중에도 기억하며 Manual 복귀 시 복원됩니다.
- Manual에서 빨강/초록/파랑 원색과 보라/분홍/흰색 프리셋, ColorPicker. 원색은 다른 채널을 0으로 하며 RGB 수치를 함께 표시합니다. 자유 색은 선택 후 `적용`을 누릅니다.
- 마지막 접근 이후 10/30/60초 소등 시간 변경. 기본값은 10초입니다.
- 거리, 실제 전원/모드/색/밝기/타이머를 BLE 알림으로 표시합니다.
- 명령을 보낸 직후 성공으로 간주하지 않고, 보드의 해당 명령 적용 결과를 기다립니다.
- 연결 실패/끊김/권한 거부/검색 시간 초과를 표시하고 끊김 중에는 제어를 막습니다.
- 기본 데모와 거리 슬라이더도 유지합니다. 데모는 40cm 이내에서 즉시 켜지고 실제 보드는 연속 2회 감지를 확인합니다.

검색은 12초 후 멈추며 다시 검색할 수 있습니다. 연결과 특성 확인은 최대 12초, 명령 적용 응답은 최대 5초 기다립니다. 활성 앱에서 6초 이상 상태를 받지 못하면 연결을 해제하고 마지막 상태로 표시합니다. 앱은 하나의 명령만 진행하며 타임아웃한 명령을 자동 재전송하지 않습니다.

앱이 비활성화되면 검색을 멈추고 복귀 시 상태를 재조회합니다. 백그라운드 BLE 모드는 선언하지 않았습니다. 앱을 닫거나 연결을 해제해도 보드는 현재 모드/설정을 유지합니다. Auto에서는 자동 점등/소등이 계속되고 Manual에서는 수동 전원을 유지합니다. 보드 설정은 재부팅하면 menuconfig 기본값으로 돌아갑니다.

`BoardClient.swift`는 이전 HTTP 구현을 CoreBluetooth 구현으로 교체했습니다. `Info.plist`에는 `NSBluetoothAlwaysUsageDescription`을 선언했고 기존 HTTP/로컬 네트워크 예외는 제거했습니다. 전송 형식과 UUID는 [BLE_PROTOCOL.md](../docs/BLE_PROTOCOL.md)에 정리했습니다.

## 테스트

Xcode `⌘U` 또는 `xcrun simctl list devices available`에서 확인한 시뮬레이터 ID로 실행합니다. 아래 `<SIMULATOR_ID>`를 실제 ID로 바꿉니다.

```sh
cd iOS
xcodebuild -project UFOLight.xcodeproj -scheme UFOLight \
  -destination 'platform=iOS Simulator,id=<SIMULATOR_ID>' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO test
```

12개 XCTest에서 기존 제어 로직, 자동 초록 고정/수동 색 복원, RGB 유지/범위 검증, C와 공유하는 명령/상태 테스트 벡터, 잘못된 BLE 패킷 거부를 확인합니다. XCTest 성공이 실제 Bluetooth 링크 검증을 의미하지는 않습니다.
