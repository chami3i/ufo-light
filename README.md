# UFO Light

ESP32-C6와 HC-SR04 초음파 거리 센서, RGB LED를 사용하는 조명입니다. SwiftUI iOS 앱에서 Bluetooth LE로 모드·전원·색·밝기·자동 소등 시간을 제어합니다.

## 폴더 구성

- [iOS/](iOS/): SwiftUI 앱, Xcode 프로젝트, XCTest
- [firmware/](firmware/): ESP-IDF / C 펌웨어, 빌드 설정, 상태 로직 테스트
- [docs/BLE_PROTOCOL.md](docs/BLE_PROTOCOL.md): 앱과 보드가 공유하는 BLE 통신 규격

## 시작하기

1. [펌웨어 안내](firmware/README.md)에 따라 배선하고 ESP32-C6에 펌웨어를 올립니다.
2. `iOS/UFOLight.xcodeproj`를 Xcode로 열고 본인의 Signing Team을 선택합니다.
3. 실제 iPhone에서 앱을 실행하고 앱 안의 주변 조명 검색으로 `ufo-light`에 연결합니다.

앱은 iOS 17 이상을 대상으로 합니다. Auto 모드는 앱 연결 없이도 접근 감지 후 점등하고, 마지막 감지 후 기본 10초가 지나면 소등합니다.

## 테스트

- iOS: [앱 테스트 안내](iOS/README.md#테스트)에 따라 Xcode에서 실행합니다.
- 펌웨어: [펌웨어 안내](firmware/README.md)의 호스트 C 테스트 명령으로 상태 로직을 검사합니다.

실제 BLE 통신과 센서·LED 동작은 보드와 iPhone에서 별도로 확인해야 합니다.
