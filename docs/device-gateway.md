# Windows Device Gateway

**Home → Connect the SERVOPACK.**에서 게이트웨이의 HTTPS 주소와 토큰을 입력한다. 이 구현은 게이트웨이가 컨트롤러에 사전 설정된 Modbus/TCP 레지스터를 읽는 경로를 제공한다. 화면에 표시하는 컨트롤러명, 신호명, 단위와 환산은 현장 매핑에 따른다. Yaskawa는 MPiec의 Modbus/TCP 서버 설정과 IEC 주소 매핑을 공식 문서에 설명한다. [MPiec 서버 구성](https://www.yaskawa.com/downloads/search-index/details?docnum=AN.MPIEC.13&showType=details) · [MPiec 워드 순서](https://www.yaskawa.com/delegate/getAttachment?cmd=documents&documentId=TN.MPIEC.02&documentName=TN.MPIEC.02+-+Endianness+and+Byte+Swapping.pdf)

## 현장 입력

- 설치자가 승인한 컨트롤러의 주소, 포트, Unit ID, Holding 또는 Input Registers의 **0부터 시작하는 주소**, 연속 읽기 길이가 필요하다. 예를 들어 HMI 표기가 40001이라면 문서가 그 표기법을 사용하는 경우 요청 주소는 0이다. [Modbus 기능 코드와 주소 범위](https://www.modbus.org/docs/Modbus_Application_Protocol_V1_1b3.pdf)
- `gateway/profile.example.json`을 `gateway/profile.json`으로 복사해 현장 매핑을 입력한다. 예시 파일에는 실제 컨트롤러 주소나 Yaskawa 레지스터 맵이 없다.
- `function`은 Holding Registers 3 또는 Input Registers 4다. `address`와 `count`는 한 요청의 연속 블록이며 최대 125레지스터다. 각 신호의 `offset`은 그 블록 안의 상대 워드 번호다. `kind`는 `u16`, `i16`, `u32`, `i32`, `f32`를 지원한다. `word_order`는 32비트 워드 순서인 `high_first` 또는 `low_first`다. `scale`과 `unit`은 현장 매핑에 맞춘다.
- 컨트롤러가 먼저 해당 값을 레지스터에 공개하도록 구성되어 있어야 한다. SERVOPACK의 모델·축과 Pn 번호를 자동으로 식별하거나 읽는 기능은 아직 구현 단계다.

## 실행

Python 3.10 이상이 설치된 Windows에서 프로젝트 루트 경로의 PowerShell을 연다.

```powershell
$env:SERVO_GATEWAY_TOKEN = py -3 -c "import secrets; print(secrets.token_urlsafe(32))"
py -3 gateway/servo_gateway.py --profile gateway/profile.json
```

위 기본 모드는 게이트웨이를 실행한 같은 컴퓨터에서만 `http://127.0.0.1:8765`로 접속할 수 있다. Mac 또는 다른 PC에서 접근하려면, 운영자가 할당한 Windows 인터페이스 IPv4 주소에 바인딩하고 해당 DNS 이름 또는 IP와 일치하는 인증서·키를 지정한다.

```powershell
py -3 gateway/servo_gateway.py --profile gateway/profile.json --listen <Windows-IPv4> --cert <certificate.pem> --key <private-key.pem>
```

Flutter에서 `https://<게이트웨이-이름>:8765`와 같은 프로세스 토큰을 입력한다. 앱은 OS가 신뢰하는 인증서를 검증한다. 게이트웨이의 네트워크 리스너는 TLS 1.2 이상을 사용한다. 이 연결의 토큰은 앱의 소스나 로컬 설정에 저장하지 않는다. 게이트웨이에서 컨트롤러까지는 컨트롤러가 제공하는 Modbus/TCP 연결이다.

첫 스냅샷을 받아야 `CONTROLLER ONLINE`이 표시된다. 정상 응답 후 약 1초마다 새 읽기를 시작한다. 연결이 실패하면 자동 읽기를 중지하고 마지막 값은 `Last successful sample`로 구분한다. `Retry`는 같은 세션을 재시도하고, `Disconnect`나 탭 닫기는 세션을 끝낸다.

## 검증 범위

- 자동화 검증은 로컬 Modbus/TCP 테스트 서버를 사용한다. Dart → 검증된 HTTPS → Python Gateway → 테스트 컨트롤러를 통과했다. macOS 릴리스 테스트 인스턴스에서 온라인 및 값 표시와 서버 종료 후 마지막 성공값이 표시되는 상태도 확인했다. 실제 Yaskawa 컨트롤러에서 레지스터 맵, 스케일, 폴링 동작과 SigmaWin+ 표시값을 대조하는 현장 검증이 남아 있다.
- 게이트웨이는 사전 설정된 블록의 읽기와 조회만 제공한다. USB·MECHATROLINK 직접 연결, 장치 탐색, 네이티브 Pn 읽기·쓰기, 실시간 트레이스 수집, 운전·안전 제어는 별도 장치 어댑터의 구현 범위다.

```sh
python3 -m unittest discover -s gateway -v
flutter test test/gateway_client_test.dart
```
