# AI Servo Studio

SigmaWin+ Ver.7 호환 기능을 단계적으로 구축하는 Flutter 기반 오프라인 서보 엔지니어링 앱입니다.

- **파라미터**에서 SigmaWin+ Σ-X CSV를 검색하고 원본값·표시값·단위를 확인합니다. SGDXS-R70A40A의 검증된 9개 항목에는 문서 범위와 환산값이 표시됩니다.
- **프로젝트**에서 같은 모델의 CSV 스냅샷 두 개를 비교합니다. 기준 CSV를 선택한 뒤 **비교값 편집**으로 문서 범위가 확인된 후보값을 만들 수 있습니다. 데스크톱에서는 JSON 프로젝트와 CSV를 저장합니다.
- **트레이스**에서 SigmaWin+ 그래프 CSV와 File-Spec 17 단일 축 STD를 열어 채널별 파형, 평균·RMS·P-P와 FFT를 확인합니다. 기타 UTF-8 CSV는 헤더, 첫 데이터 레코드, 시간 단위 및 채널을 지정할 수 있습니다.
- **시뮬레이션**에서 정규화 2차 모델의 기준·후보 계단 응답, 오버슈트 및 정착시간을 비교합니다.

```sh
flutter pub get
flutter analyze
flutter test
flutter run -d macos
```

지원 파일 계약과 플랫폼 제약은 [아키텍처](docs/architecture.md)에, 원본 메뉴·모듈의 조사 결과와 실제 구현 상태는 [기능 인벤토리](docs/feature-inventory.md)에 있습니다.
