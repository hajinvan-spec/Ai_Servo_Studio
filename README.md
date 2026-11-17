# AI Servo Studio

SigmaWin+ Ver.7 호환 기능을 단계적으로 구축하는 Flutter 기반 오프라인 서보 엔지니어링 앱입니다.

- **파라미터**에서 SigmaWin+ Σ-X 내보내기 CSV를 검색하고 원본값, 표시값 및 단위를 확인합니다.
- **프로젝트**에서 CSV 스냅샷 두 개를 선택하고 같은 모델의 축을 비교합니다. 데스크톱에서 자체 JSON 프로젝트 및 CSV를 저장할 수 있습니다.
- **트레이스**에서 첫 열이 `time_s`인 UTF-8 측정 CSV를 열고 채널별 파형, 평균·RMS·P-P와 FFT를 확인합니다.
- **시뮬레이션**에서 정규화 2차 모델의 기준·후보 계단 응답, 오버슈트 및 정착시간을 비교합니다.

```sh
flutter pub get
flutter analyze
flutter test
flutter run -d macos
```

지원 파일 계약과 플랫폼 제약은 [아키텍처](docs/architecture.md)에, 원본 메뉴·모듈의 조사 결과와 실제 구현 상태는 [기능 인벤토리](docs/feature-inventory.md)에 있습니다.
