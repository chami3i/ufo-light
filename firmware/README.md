# ufo-light · ESP32-C6 RGB Auto 펌웨어

ESP-IDF / C 펌웨어입니다. **HC-SR04 [SZH-EK004] + RGB LED 모듈 [SZH-EK058]**을 사용합니다. NimBLE로 iOS 앱과 연결해 모드/전원/색/밝기/소등 시간을 변경하고 실제 상태를 알립니다. Auto 모드는 앱 없이도 동작합니다. Wi-Fi/HTTP는 사용하지 않습니다. [BLE 통신 규격](../docs/BLE_PROTOCOL.md).

## 기본 동작

- 부팅 직후 외부 LED는 OFF.
- BLE 이름은 `ufo-light`이며 앱에서 검색합니다. 연결을 해제해도 현재 모드/설정은 유지합니다. Auto는 센서/소등을 계속 실행하고 Manual은 수동 전원을 유지합니다. 재부팅하면 설정은 초기값으로 돌아갑니다.
- BLE 명령은 큐를 거쳐 센서 태스크에서 처리합니다. 앱에는 명령 번호와 적용 결과를 알립니다. Auto에서 수동 전원/색상 명령은 거부하고, Manual은 센서/타이머를 무시합니다. Auto 복귀 때 연속 접근 감지를 새로 확인합니다.
- **Auto 점등 색은 고정 초록** `R=0, G=255, B=100` (`#00FF64`)입니다. LEDC 3채널 PWM으로 RGB를 각각 제어하며 밝기는 별도로 곱합니다. 소등 시 세 채널을 모두 끄고, 다음 접근 때 같은 초록색으로 켭니다. Manual에서는 색을 바꿀 수 있고, Auto를 거쳐 다시 Manual로 돌아오면 마지막 수동 색을 복원합니다.
- HC-SR04의 Echo 펄스를 GPIO 양쪽 에지 인터럽트로 측정합니다. `거리(cm) = 펄스 폭(µs) / 58`.
- 측정이 끝난 뒤 100ms를 쉬고 다음 측정을 시작합니다. Echo 응답은 최대 35ms 기다립니다.
- **2~40cm에서 연속 2회** 측정되면 켜집니다. 단발성 튐으로 켜지는 것을 줄이기 위한 확인 과정입니다.
- 가까운 물체가 계속 있으면 마지막 감지 시각을 갱신하며 켜진 상태를 유지합니다.
- 마지막 확인된 접근 감지 후 **10초**가 지나면 꺼집니다.
- Echo 누락, 고정 HIGH, 2~400cm 범위 밖 측정값은 감지로 처리하지 않습니다. 측정 실패가 계속되어도 10초 소등은 진행합니다.
- HC-SR04는 물체의 거리를 측정하므로 사람을 구분하지 않습니다. 2cm 미만은 측정 보장 범위 밖입니다.

## 배선 (전원을 분리한 상태에서 작업)

기본 GPIO는 **ESP32-C6-DevKitC-1 기준 예시**입니다. ESP32-C6는 칩 이름이므로 다른 개발 보드에서는 핀 노출/사용 여부를 확인해야 합니다. 아래 숫자는 헤더 순번이 아닌 GPIO 번호입니다.

| 부품 | 연결 |
| --- | --- |
| HC-SR04 VCC | 보드의 5V 전원 |
| HC-SR04 GND | 보드 GND |
| HC-SR04 Trig | GPIO18 |
| HC-SR04 Echo | 분압을 거쳐 GPIO19 |
| RGB 모듈 **R** | GPIO20 → R |
| RGB 모듈 **G** | GPIO21 → G |
| RGB 모듈 **B** | GPIO22 → B |
| RGB 모듈 공통 **− / GND** | GND (공통 캐소드형 기준) |

사용자가 제공한 HW-479 실물 사진에서 색상별 `151`(150Ω) 저항과 공통 `−` 핀을 확인했습니다. 추가 330Ω 없이 위와 같이 연결합니다. **LED가 보이고 핀이 아래를 향한 사진 기준 왼쪽부터 B/G/R/−**였으므로, 그림의 좌우 순서 대신 실물의 인쇄 글자를 기준으로 연결하세요. RGB의 `−`를 보드 GND에 암–암으로 직접 연결해도 됩니다.

```text
GPIO20 ── R
GPIO21 ── G      RGB 모듈 (내장 저항 있음)
GPIO22 ── B
GND ───── −
```

실물이 공통 애노드형으로 확인된 경우에만 `menuconfig → UFO Light → Common-anode RGB module`을 켜고 공통 `+`를 **3V3**에 연결합니다. 코드는 LEDC 출력 반전으로 처리합니다. 이 직접 GPIO 시험 배선에서 공통 `+`를 **5V에 연결하지 않습니다**. 5V에서 더 큰 밝기/전류로 구동하려면 별도의 적절한 드라이버 회로가 필요합니다.

**일반적인 5V HC-SR04의 Echo를 ESP32 GPIO에 직결하지 마세요.** 보유한 SZH-EK004의 전압 사양을 확인하고, 5V Echo이면 다음과 같이 분압합니다.

```text
HC-SR04 Echo ── [10kΩ ①] ──┬── GPIO19
                            │
                         [10kΩ ②]
                            │
                         [10kΩ ③]
                            │
                           GND
```

보유 저항에 맞춰 외부 저항은 **10kΩ 3개**를 사용합니다. ②·③은 직렬로 20kΩ이며 분기점에 GPIO19를 연결합니다. 저항비 기준 5V를 약 3.3V로 낮추고, 현재 코드의 45kΩ 전형값 내부 풀다운까지 포함하면 약 2.9V가 예상됩니다. 앞서 제안한 1kΩ+1.5kΩ 대신 이 구성을 사용할 수 있습니다. 센서/보드/분압의 GND를 공통으로 연결합니다. Trig는 3.3V GPIO 신호입니다.

RGB는 ESP32의 3.3V GPIO 신호로 낮은 전류에서 먼저 시험합니다. 실제 색과 밝기는 각 LED의 순방향 전압, 저항과 확산 구조에 따라 달라집니다. 특히 파랑/초록이 충분히 밝지 않을 수 있으며 RGB 혼합 백색은 전용 백색 LED와 다릅니다. 보드 내장 주소지정 RGB LED용 코드가 아닙니다.

하우징 안에서는 센서 송수신부가 벽/바닥을 향하지 않게 하세요. 먼저 하우징 밖에서 손이나 평평한 물체로 거리 변화와 LED를 확인합니다.

## 빌드와 설정

ESP-IDF 6.0.2 환경을 활성화한 뒤 저장소 루트에서 실행합니다. `$IDF_PATH`는 설치한 ESP-IDF 경로입니다.

```sh
source "$IDF_PATH/export.sh"
cd firmware
idf.py set-target esp32c6
idf.py menuconfig
idf.py build
```

`menuconfig → UFO Light`에서 TRIG/ECHO/R/G/B GPIO, 공통 극성, `Manual default color - red/green/blue`(각 0~255), 감지 거리, 소등 시간, 연속 감지 횟수, PWM 밝기(기본 100%)를 바꿀 수 있습니다. 핀 5개는 서로 달라야 합니다. USB/플래시/부트 스트래핑 등 보드가 사용하는 핀은 피하세요. `set-target`은 기존 설정을 초기화할 수 있으므로 최초 설정 때만 실행합니다.

수동 기본 색은 위 설정에서 정하고 Manual 모드에서 앱의 BLE 명령으로 변경합니다. Auto 색은 menuconfig와 무관하게 RGB(0,255,100)으로 고정됩니다. 기본 밝기는 menuconfig 값에서 Low(30%) / Medium(65%) / High(100%) 단계로 매핑합니다. 소등 시간은 BLE 규격과 동일하게 10/30/60초만 지원합니다.

보드를 USB 데이터 케이블로 연결한 뒤 실제 포트를 확인합니다.

```sh
ls /dev/cu.*
idf.py -p /dev/cu.usbmodemXXXX flash monitor
```

위 포트는 예시입니다. 실제 연결된 `/dev/cu.*` 이름으로 교체합니다. 시리얼 모니터 종료는 `Ctrl+]`. 업로드 실패 시 보드 설명서의 BOOT/RESET 절차를 확인합니다.

## 확인 순서

1. 모니터에서 `ufo_ble: Advertising as ufo-light`를 확인한 뒤 iOS 앱에서 검색합니다. `AUTO: TRIG=18 ECHO=19 R=20 G=21 B=22` 및 `RGB=0,255,100` 시작 로그를 확인합니다.
2. 1초 간격 거리 로그가 실제 물체 이동과 함께 변하는지 확인합니다.
3. 40cm 안으로 접근하면 `LED ON`, 멀어진 뒤 약 10초 후 `LED OFF`가 출력되어야 합니다.
4. 가까운 물체를 10초 이상 유지해도 켜져 있어야 합니다.
5. `No valid echo`만 나온다면 VCC/GND, Echo 분압, 핀 설정, 센서 방향을 확인합니다. 센서 오류도 일정 시간 후 소등되어야 합니다.

컴퓨터에서 하드웨어 없이 상태 로직만 검사:

```sh
cc -std=c11 -Wall -Wextra -Werror -I main main/auto_light.c test/auto_light_test.c -o /tmp/ufo-auto-test
/tmp/ufo-auto-test
cc -std=c11 -Wall -Wextra -Werror -I main main/rgb_light.c test/rgb_light_test.c -o /tmp/ufo-rgb-test
/tmp/ufo-rgb-test
```

BLE 명령/상태 및 공통 패킷 벡터 검사:

```sh
cc -std=c11 -Wall -Wextra -Werror -I main main/auto_light.c main/control_state.c test/control_state_test.c -o /tmp/ufo-control-state-test
/tmp/ufo-control-state-test
```

이 검사는 상태 로직에 대한 것이며 실제 초음파 측정 정확도, 배선, LED 구동은 보드에서 확인해야 합니다. 현재 GPIO 인터럽트 방식은 첫 시제품용입니다. 통신 부하에서 거리 오차가 커지면 RMT 하드웨어 캡처를 검토합니다.

참고: [HC-SR04 데이터시트](https://cdn.sparkfun.com/datasheets/Sensors/Proximity/HCSR04.pdf), [ESP32-C6-DevKitC-1 핀맵](https://docs.espressif.com/projects/esp-dev-kits/en/latest/esp32c6/esp32-c6-devkitc-1/user_guide.html).
