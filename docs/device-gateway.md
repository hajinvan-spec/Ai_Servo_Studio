# Device Gateway

**Home → Connect the SERVOPACK.**에서 게이트웨이 프로그램이 실행되는 컴퓨터의 주소와 게이트웨이가 발급한 토큰을 입력한다. 게이트웨이는 프로필에 설정된 컨트롤러의 Modbus/TCP 레지스터를 읽는다. 화면에 표시하는 컨트롤러명, 신호명, 단위와 환산은 현장 매핑에 따른다. [MPiec 서버 구성](https://www.yaskawa.com/downloads/search-index/details?docnum=AN.MPIEC.13&showType=details) · [MPiec 워드 순서](https://www.yaskawa.com/delegate/getAttachment?cmd=documents&documentId=TN.MPIEC.02&documentName=TN.MPIEC.02+-+Endianness+and+Byte+Swapping.pdf)

macOS에서 **USB 연결**은 CN7을 통해 Sigma-7 모델명, 피드백 속도 원본값, 현재 알람과 드라이브 상태를 약 1초마다 읽는다. 기본 국번은 1이다. 첫 조회가 성공하면 **USB ONLINE**이 표시되며, 실패하면 **USB OFFLINE**으로 전환하고 마지막 성공값을 구분해 표시한다. **USB 다시 시도**는 조회를 재개하고 **USB 연결 해제**는 조회를 중지한다. 이 경로는 Android 버전 14 소스의 USB Bulk 전송과 MEMOBUS 읽기를 참고했으며 게이트웨이 주소·토큰이 필요 없다.

- `SGD7S-R90A20A`의 **전체 읽기**는 제공된 Σ-7 카탈로그 292개 항목을 조회한다. 장비가 조회를 거절한 항목은 빈 값으로 저장하며, 파라미터 표에서 원본값, 환산 표시값, 레지스터 크기를 확인할 수 있다.
- **USB 파라미터 쓰기**는 `Pn100`–`Pn103`의 원본값을 변경한다. 쓰기 직전에 드라이브 기종, 현재값 및 베이스블록 상태를 확인하고, 응답 뒤 같은 파라미터를 다시 읽어 결과를 확인한다.
- **USB 트레이스 기록**은 Mac에서 속도 지령과 피드백 원본값을 약 100 ms 간격으로 최대 300개 기록한다. Trace의 CSV는 실제 샘플 시각을 `usb_time_s`에 보존한다. USB 기록의 **튜닝 분석**은 두 신호와 RMS·최대 추종 오차를 보여 준다.

## 현장 입력

- 설치자가 승인한 컨트롤러의 주소, 포트, Unit ID, Holding 또는 Input Registers의 **0부터 시작하는 주소**, 연속 읽기 길이가 필요하다. 예를 들어 HMI 표기가 40001이라면 문서가 그 표기법을 사용하는 경우 요청 주소는 0이다. [Modbus 기능 코드와 주소 범위](https://www.modbus.org/docs/Modbus_Application_Protocol_V1_1b3.pdf)
- `gateway/profile.example.json`을 `gateway/profile.json`으로 복사해 현장 매핑을 입력한다. 예시 파일에는 실제 컨트롤러 주소나 Yaskawa 레지스터 맵이 없다.
- `function`은 Holding Registers 3 또는 Input Registers 4다. `address`와 `count`는 한 요청의 연속 블록이며 최대 125레지스터다. 각 신호의 `offset`은 그 블록 안의 상대 워드 번호다. `kind`는 `u16`, `i16`, `u32`, `i32`, `f32`를 지원한다. `word_order`는 32비트 워드 순서인 `high_first` 또는 `low_first`다. `scale`과 `unit`은 현장 매핑에 맞춘다.
- 컨트롤러가 먼저 해당 값을 레지스터에 공개하도록 구성되어 있어야 한다. SERVOPACK의 모델·축과 Pn 번호를 자동으로 식별하거나 읽는 기능은 아직 구현 단계다.

## 실행

Python 3.10 이상을 사용한다. 앱을 사용하는 Mac에서 컨트롤러에 접근할 수 있다면, 설정한 `gateway/profile.json`을 준비하고 프로젝트 루트에서 아래 명령을 실행한다.

```sh
python3 gateway/servo_gateway.py --profile gateway/profile.json --generate-token
```

터미널의 `Gateway address`와 `Gateway token`을 앱에 입력하고 터미널을 실행 상태로 둔다. 기본 주소는 `http://127.0.0.1:8765`이며 같은 컴퓨터에서 접속할 때 사용한다. `--generate-token`을 사용하면 재시작할 때마다 새 토큰이 발급된다. 운영 환경에서 토큰을 별도로 관리할 경우 `--generate-token`을 생략하고 기존 `SERVO_GATEWAY_TOKEN` 환경변수를 사용한다.

Windows PC에서 실행하고 Mac에서 접속하려면, Windows의 프로젝트 루트에서 PowerShell을 연다. 운영자가 할당한 Windows 인터페이스 IPv4 주소에 바인딩하고 해당 DNS 이름 또는 IP와 일치하는 인증서와 키를 지정한다.

```powershell
py -3 gateway/servo_gateway.py --profile gateway/profile.json --listen <Windows-IPv4> --cert <certificate.pem> --key <private-key.pem> --generate-token
```

앱에서 `https://<게이트웨이-이름>:8765`와 터미널에 출력된 토큰을 입력한다. 앱은 OS가 신뢰하는 인증서를 검증한다. 게이트웨이의 네트워크 리스너는 TLS 1.2 이상을 사용한다. 앱은 토큰을 로컬 설정에 저장하지 않는다. 게이트웨이에서 컨트롤러까지는 컨트롤러가 제공하는 Modbus/TCP 연결이다.

첫 스냅샷을 받아야 `CONTROLLER ONLINE`이 표시된다. 정상 응답 후 약 1초마다 새 읽기를 시작한다. 연결이 실패하면 자동 읽기를 중지하고 마지막 값은 `Last successful sample`로 구분한다. `Retry`는 같은 세션을 재시도하고, `Disconnect`나 탭 닫기는 세션을 끝낸다.

## 검증 범위

- 자동화 검증은 로컬 Modbus/TCP 테스트 서버를 사용한다. Dart → 검증된 HTTPS → Python Gateway → 테스트 컨트롤러를 통과했다. macOS 릴리스 테스트 인스턴스에서 온라인 및 값 표시와 서버 종료 후 마지막 성공값이 표시되는 상태도 확인했다. 실제 Yaskawa 컨트롤러에서 레지스터 맵, 스케일, 폴링 동작과 SigmaWin+ 표시값을 대조하는 현장 검증이 남아 있다.
- 게이트웨이는 사전 설정된 블록의 읽기와 조회만 제공한다. USB·MECHATROLINK 직접 연결, 장치 탐색, 네이티브 Pn 읽기·쓰기, 실시간 트레이스 수집, 운전·안전 제어는 별도 장치 어댑터의 구현 범위다.

```sh
python3 -m unittest discover -s gateway -v
flutter test test/gateway_client_test.dart
```
