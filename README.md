# AI Servo Studio

SigmaWin+ Ver.7의 오프라인 작업 순서를 따르는 Flutter 서보 엔지니어링 앱입니다.

1. **Start → Start SigmaWin+ offline.**에서 CSV가 제공하는 SERVOPACK 모델·축을 선택하고 **Add**를 누릅니다.
2. SERVOPACK **Menu → Edit Parameters**에서 Category, Hierarchy, Descriptions를 사용합니다. 검증된 SGDXS-R70A40A 값 셀은 더블클릭 후 Enter로 편집합니다. **Import**로 CSV, File-Spec 2 USRS 또는 지원되는 구형 USR 백업을 엽니다. USR과 USRS는 축별 원본 레지스터값을 읽기 전용으로 표시하며 **Export**는 CSV를 저장합니다.
3. **Compare and Apply**는 기준과 작업본을 로컬 Project 비교 화면에 올립니다. **Save to Project**는 자체 JSON 프로젝트로 저장하고, **Open in Edit Parameters**는 프로젝트 안의 스냅샷을 편집 표에 엽니다.
4. **Menu → Trace → Open**에서 SigmaWin+ 그래프 CSV 또는 단일 축 File-Spec 17 STD를 엽니다. History에서 기록을 전환하고, 채널별 눈금, Cursor, Zoom In, FFT를 사용합니다. 체크박스로 기록을 선택하면 **Overlap**에서 처음 선택한 기록을 기준으로 같은 채널·단위의 파형을 최대 10개 겹쳐봅니다.

**Home → Connect the SERVOPACK.**에서 Device Gateway에 연결해 컨트롤러의 사전 매핑 신호를 읽을 수 있습니다. [게이트웨이 설정](docs/device-gateway.md)에서 필요한 현장 정보를 확인하세요. 시뮬레이터는 우측 **Tools → Simulation**에서 엽니다.

```sh
flutter pub get
flutter analyze
flutter test
flutter run -d macos
```

지원 파일 계약과 플랫폼 제약은 [아키텍처](docs/architecture.md)에, 원본 메뉴·모듈의 조사 결과와 실제 구현 상태는 [기능 인벤토리](docs/feature-inventory.md)에 있습니다.
