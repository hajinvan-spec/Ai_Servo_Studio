# AI Servo Studio 아키텍처 및 검증 계획

## 현재 경계

| 모듈 | 위치 | 역할 |
| --- | --- | --- |
| 파일 파서·파라미터 | `lib/sigma_csv.dart`, `lib/engineering/parameter_project.dart`, `lib/engineering/parameter_spec.dart` | 모델·축·파라미터·값 셀 유지, 버전 1 프로젝트, 같은 모델 축 비교, 검증된 파라미터의 오프라인 편집, CSV 재생성 |
| 오프라인 분석 | `lib/engineering/trace_analysis.dart`, `lib/engineering/sigmawin_trace.dart`, `lib/engineering/step_response.dart` | 파형 검증·지표·스펙트럼 및 정규화 계단응답. Flutter·장치·네트워크 의존성 없는 Dart |
| UI와 파일 선택 | `lib/main.dart`, `lib/workspaces/`, `lib/studio_files.dart` | 4개 작업 영역, Flutter 파일 선택, 그래프·프로젝트·CSV 표시. 데스크톱/모바일에서 같은 계산 엔진 사용 |
| Windows Gateway | `gateway/servo_gateway.py`, `lib/online/gateway_client.dart` | 설정된 Modbus/TCP 레지스터를 읽는 Gateway와 Flutter Controller Monitor. Windows 네이티브 장치 어댑터는 설계 단계 |
| AI 분석 Tool/RAG | 설계 단계 | 분석 엔진 결과와 승인된 문서의 조회 도구부터 연결. 측정인지 모델 계산인지 호출 결과가 명시 |

### SigmaWin+ 화면과 동작의 기준

- 설치본 Help §2.3의 `0034_img004/005/006/011/012`와 복원된 `ShellView.xaml`·`HomeMenuView.xaml`을 홈 → 모델 선택 → SERVOPACK 작업공간 → 축별 기능 메뉴의 기준으로 사용했다. 모델 선택 범위는 가져온 CSV 헤더에 있는 모델·축이다. 기능 목록의 분류는 설치본 `Data/Function/ModuleFunctions.xml`의 Classic 구조와 대응한다.
- Help의 `0077_img001`·`0078_img001`·`0079_img003`과 복원된 `ParameterMenuView.xaml`·`ParameterEditGridView.xaml`을 기준으로 리본, 왼쪽 카테고리, 계층 펼치기, 설명 표시, 모델·축 열, 선택 및 편집 색을 구현했다. CSV에 없는 상위 파라미터 이름은 번호로만 표시한다. USR·USRS는 읽기 전용으로 열며, 축에 없는 항목은 대시로 표시한다. 상세 모델 옵션은 후속 범위다.
- Help §7.10의 `0474_img001`·`0478_img003`을 기준으로 Trace 도구 모음, 가져온 기록 이력, 어두운 그래프, 개별 채널 축을 배치했다. 오프라인 재생에서 Cursor와 줌을 제공하며, 주파수 분석은 별도 FFT 버튼으로 연다. History 체크 순서에서 첫 항목을 기준으로 삼아 Overlap에 최대 10개 기록을 표시한다. 장치 수집과 트리거 설정은 미구현이다.
- 앱 이름은 AI Servo Studio를 사용하고, 핵심 오프라인 동작은 기존 Dart 엔진과 연결했다. 원본 바이너리·Help 이미지·디컴파일 소스는 앱 번들에 포함하지 않았다.

### 파일 계약

- 파라미터 CSV는 확보한 SigmaWin+ Σ-X 내보내기 형식이며 UTF-8(BOM 가능), 모델/축 헤더 두 행과 `No.`, `Name`, `Unit` 열을 요구한다. 코드·표시 문자열·원본 셀을 유지한다. CSV 내보내기는 내용을 보존하는 재직렬화이고 BOM과 인용 등 파일의 바이트 배치는 달라질 수 있다.
- `.usrs`는 File-Spec 2와 `User Parameters Data File` 헤더를 확인한다. 첫 축의 `UserPrmCnt`·`UserPrm`과 이후 축의 `-2`, `-3` 접미사 및 축별 레코드 수를 검증한다. `.usr`는 같은 File-Spec 2 구조 및 File-Spec 1 또는 버전 표시가 없는 축 파일 중 `SERVO-TYPE`과 16진 Pn 번호·10진수 값을 포함하는 구성을 연다. 레지스터 크기와 BTO는 파일에 있는 경우 보존한다. 단일 축 USRS 실파일 두 개와 복원된 코드 기반의 다축 USRS·구형 USR 테스트 데이터로 확인했다. 이름·단위가 파일에 없는 항목은 보이지 않거나 대시로 표시한다. JSON 프로젝트의 선택적 `backupRegisters` 배열이 바이트 크기·BTO를 보존하며 표시 CSV 내보내기는 원본 백업 파일을 생성하지 않는다. 원본 파일의 주석·주소·일련번호는 프로젝트에 복제하지 않는다.
- 축 비교는 헤더의 선행 장비 순번을 제외한 모델 표기가 같을 때 전체 파라미터 번호로 조인한다. 비트·니블 및 뱅크 접두사는 보존한다. 값을 수치로 변환하지 않고 원본 코드/메타데이터/추가/누락으로 구분한다. 모델 또는 번호가 모호하면 비교를 중단한다. 펌웨어 동일성은 CSV로 판독할 수 없다.
- 버전 1 프로젝트는 UTF-8 JSON 오브젝트다. `format: "ai-servo-studio"`, `version: 1`, `name`, `baseline: {source, csv}`, `baselineAxis`, 선택적인 `candidate: {source, csv}`와 `candidateAxis`를 저장한다. 축 인덱스는 0부터 시작한다. 프로젝트는 원본 CSV 경로에 의존하지 않는다. 데스크톱 저장은 OS 파일 선택으로 승인된 경로에 수행한다. 모바일은 현재 파일 열기만 제공한다. SQLite는 축·측정 세션 검색과 갱신이 필요한 단계에서 검토한다.
- 일반 트레이스 CSV는 `time_s`를 자동 인식한다. 다른 UTF-8 쉼표 구분 CSV에서는 초기 50개 레코드에서 헤더를, 헤더 다음 12개 레코드에서 첫 데이터 레코드를 선택하고, 시간 열과 단위(s/ms/µs), 고유한 채널을 지정한다. 유한 실수 샘플 8~262144개와 최대 16개 채널을 지원한다. 시간 간격 편차는 평균 간격의 1% 이내다. 전체 표본에서 평균·RMS·P-P를 계산한다. FFT는 2의 거듭제곱 개수에 맞춘 첫 구간에 평균 제거와 Hann 창을 적용한다. 최대 스펙트럼 성분은 기계적 공진으로 식별되지 않으므로 공진 검증은 별도 가진 데이터나 FRF가 필요하다.
- SigmaWin+ 그래프 CSV는 `[TRACE DATA]` 뒤의 슬롯명, 이름, 단위, 숫자 레코드를 읽고 `Unsetting` 채널을 제외한다. STD는 `FileType,Trace Data File`·`File-Spec,17`의 단일 축에서 채널 메타데이터와 순서가 맞는 샘플 블록을 읽는다. 시간 간격은 `SamplingCycle × SettingCycle` µs로 계산한다. Sigma-7 Component Ver7.42의 실제 STD 70개를 읽었고, 대응하는 CSV 2개와 모든 시간·채널 샘플을 대조했다. 현장 파일은 테스트 저장소·앱 배포물에 포함하지 않는다. MPE720의 `[TYPE=TRACE]` CSV는 별도 포맷으로 자동 인식을 검증하지 않았다.
- Trace Overlap은 Help §7.10.4에 따라 첫 기록을 기준으로 삼는다. 이름과 단위가 일치하고 각 파일에 단일하게 존재하는 채널만 비교한다. CSV의 축 접미사와 STD의 슬롯 접미사는 매칭에서 제거하되 원본 채널명은 보존한다. 기록에 저장된 시간과 공통 수직 눈금을 사용한다. RMS와 P-P는 파일의 전체 표본으로 계산한다.
- SGDXS-R70A40A의 `Pn100`, `Pn101`, `Pn102`, `Pn103`, `Pn104`, `Pn105`, `Pn106`, `Pn109`, `Pn10A`에는 [Σ-XS MECHATROLINK-4/III 제품 매뉴얼](https://www.yaskawa.eu.com/_downloads/download_d21542) SIEP C710812 01I, 14.2절 675~676쪽과 14.3절 762쪽의 원본 범위, 설정 단위, 문서 기본값을 적용한다. CSV의 모델·단위가 일치하는 경우에만 매칭하고, 고유한 행의 기존 10진 정수 셀만 편집한다. 변경은 프로젝트 비교본의 선택 축에만 적용한다. 원본이나 다른 축은 편집에 사용한 객체를 수정하지 않고 유지한다. 검증 범위는 문서 숫자 한계와 스케일이다.
- 시뮬레이터는 H(s) = ωₙ² / (s² + 2ζωₙs + ωₙ²)의 단위 계단 입력 응답이다. 고유주파수와 감쇠비를 조절하며 기준 및 후보를 겹쳐 표시한다. 오버슈트는 해석식, ±2% 정착시간은 샘플 기반 근사다. 실제 장비 게인, 필터 또는 설정값으로 변환하지 않는다.

### 장치와 AI의 다음 경계

현장 매핑 신호를 읽는 구현과 실행 방법은 [Windows Device Gateway](device-gateway.md)에 있다. 모의 컨트롤러로 읽기 경로를 검증했다. 이어지는 장치 접근은 실제 장비에서 별도로 검증한다.

- Windows에서 공급사 공식 SDK 또는 승인된 API·장비로 장치 목록, 상태, 파라미터 읽기, 트레이스 취득 순서로 검증한다. 해당 DLL이 x86만 지원할 경우 승인된 x86 호스트의 입출력을 별도 프로세스로 처리하는 구조를 검토한다. C#/.NET은 Windows 서비스의 후보이고 Dart 공통 엔진은 그대로 사용한다.
- 클라이언트 연결은 TLS 인증, 권한 검증, 장비 단위 세션/배타 접근, 타임아웃, 감사 로그와 재접속 상태를 구분한다. MVP Gateway에는 읽기 전용 메서드를 정의한다. 장치 측 안전 인터록과 운전 제어는 AI/네트워크의 가용성에 의존하지 않도록 한다.
- AI Tool 후보는 `get_parameter`, `compare_parameters`, `analyze_trace`, `simulate_servo_response`다. 결과 계약에 입력·단위·시간 범위·모델/펌웨어·출처·알고리즘·가정·품질 상태를 담고, 모델 추론과 원본 측정치를 구분한다. AI에서 Windows 제어 API를 호출하는 경로를 만들지 않는다. 공식 제품 문서의 사용 권한을 확보한 뒤 버전·기종·문서 식별자가 포함된 검색을 추가한다. API 키는 서버 측 또는 OS 보호 저장소에서 다룬다.

## 단계별 종료 기준

| 단계 | 현재 범위 및 다음 종료 기준 |
| --- | --- |
| A. 인벤토리 | 설치본 메뉴·정적 의존성 기록. Windows에서 실제 기종별 메뉴 노출, 데이터·인터페이스 호출 경로를 확인하면 원본 동작 수준으로 확장 |
| B. 오프라인 프로젝트 | 실제 CSV 950행, 축 비교, 버전 1 저장·다시 열기 및 CSV 재생성. SGDXS-R70A40A 9개 파라미터의 범위·환산·오프라인 편집. 다음은 모델별 적용 범위와 원본 프로젝트 상호 운용 검증 |
| C. 분석·시뮬레이션 | 합성 신호로 FFT 및 수치 지표 검증, 해석식으로 스텝 응답 확인. 실제 SigmaWin+ STD·그래프 CSV 읽기. 다음은 측정 구간 선택, 지령과 피드백의 비교, 주파수응답과 모델 식별 검증 |
| D. Gateway | 정식 SDK/라이선스, Windows 호스트, 장비와 시험 환경 확보 후 읽기 전용 상태·통신 검증. 쓰기·운전 기능은 별도의 권한·롤백·모델 검사 및 독립 안전 검증 필요 |
| E. 플랫폼·배포 | macOS 실행, Windows 빌드·기기, iOS 시뮬레이터/실기와 Android 에뮬레이터/실기별로 파일 열기·저장·화면·회귀 검증. 지원된 파일 형식과 장치 기능을 플랫폼별로 명시 |

기능별 정적 근거와 구현 상태는 [기능 인벤토리](feature-inventory.md)에 있다.
