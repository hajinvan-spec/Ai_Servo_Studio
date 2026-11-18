# SigmaWin+ Ver.7 기능 인벤토리

2026-11-17에 설치본과 제공된 역분석 자료를 읽기 전용으로 조사했다. 표는 설치본의 메뉴·모듈에 나타난 기능과 실제 CSV에서 확인한 데이터 호환을 기록한다. 메뉴와 DLL의 연결이 파일 이름과 정적 심볼 수준에서 확인된 경우 실행 호출 경로와 구분했다. Windows에서 원본 프로그램을 실행하거나 장비·드라이버에 접속한 검증은 아직 없다.

## 기능과 후속 검증

| 기능 | 설치본·역분석 근거 | 데이터와 플랫폼 | AI Servo Studio 상태 및 검증 |
| --- | --- | --- | --- |
| 온라인·오프라인 시작, 검색, 연결, 모델·축 인식 및 재접속 | `Data/Home/HomeItems.xml`의 `Online`·`Offline`, `SWPlus.Modules.Connect`, `SWPlus.Functions.Connect`의 `CMAPUdpManager`, `SWPlus.Functions.Adapter` | Windows 장치 계층. USB에는 `Driver/USB/{x86,x64}/CpUSB.sys`와 INF, COM에는 `IFDComF7`의 Win32 COM API, MP·CM에는 `IFDMPF7`·`IFDCMF7`의 검색·등록 접근 심볼. `CommMbusF7`, `IFDUsbF7`, `YESIGMAF7`도 Windows x86 PE32. Ethernet/MECHATROLINK 세대별 프로토콜과 정확한 호출 경로는 미검증 | 오프라인 조회와 사전 매핑된 컨트롤러 신호의 Modbus/TCP 읽기 Gateway 구현. 모의 컨트롤러에서 연결과 연결 손실 검증. 네이티브 장치 탐색 및 실장비 검증이 필요 |
| 파라미터 CSV, 목록, 원본값·표시값, 비교와 축 복사 | `SWPlus.Modules.Parameter`의 `ParameterEditGridViewModel`에서 `Menu_File_Import_Csv`, `Menu_File_Export_Csv`, `Menu_File_Export_Excel`, `Menu_Compare_OtherAxis`, `Menu_Compare_ProjectFile`, 축 복사 UI 확인 | 공급된 UTF-8 CSV의 2행 헤더, 축, 번호, 단위 문자열, 값 셀. 원본 프로그램의 `USR/USRS` 및 Excel 형식 별도. 단일 축 USRS File-Spec 2의 원본 레지스터 필드를 실파일로 확인 | 실제 Σ-X 내보내기 파일 950행 조회·검색·필터·스냅샷 비교, CSV 재생성. 단일 축 USRS 두 파일과 테스트용 다축 USRS·구형 USR의 읽기·축 비교·프로젝트 왕복 검증. 원본 프로그램에 CSV를 재입력하는 경로는 미검증 |
| 파라미터 읽기·쓰기, 범위·기본값, 환산, 비트/니블, 설정 변환, Flash·재기동 | `ParameterEditGridViewModel`의 `IsFlashWriteFlg`·`ServoFlashWrite`, `USER_WIZARD`·`USERCONST_CONVERT`·`USERCONST_DIRECT`, `SWPlus.Functions.Servo`, `SWPlus.Functions.Yedbase` | CSV에는 원시 셀·단위 문자열만 있음. 모델·펌웨어별 범위, 비트 맵, 스케일, 저장·재부팅 정책은 별도 필요. 파일 기반 검증은 공통 엔진, 온라인 변경은 Windows 장치 계층 | SGDXS-R70A40A의 문서로 확인한 9개 숫자 파라미터에 한해 범위·물리 단위·기본값 표시와 비교본 편집 구현. 비트·니블, 일괄 쓰기, Flash, 재기동은 미구현 |
| 프로젝트·지원 모델·언어·계정·도움말 | 홈의 `OpenProjectFile`, `OpenDataFile`, `SaveOverWrite`, `SaveAs`, `LangSetting`, `SupportModel`, `UserLogin`, `UserDataSetting`, `Help`, `Version`; `SWPlus.Functions.Project`, `MpeProjectFileAccessService` | 원본 프로젝트 형식과 데이터베이스는 호환 미검증. 새 JSON 형식은 플랫폼 독립적 | 자체 버전 1 프로젝트의 스냅샷과 선택 축 저장·불러오기. 로컬 파일 왕복 검증. 원본 프로젝트·지원 모델 관리·다국어 설정·계정 미구현 |
| 위치·속도·토크, 지령·피드백, 상태·I/O, 진동·경보, 수명, 제품 정보 | `SWPlus.Modules.Monitor`, `CDOMonitor`, `IOSignal`, `LifeAssessment`, `ProductInfo`, `SigmaLinkII`; 설치본 `Data/Monitor/Filter`의 Motion/Status/I/O XML | 오프라인은 기록 데이터, 실시간은 시각·단위·채널 정의, 상태 및 손실 처리 필요 | 숫자 채널을 선택해 저장 파형을 표시. 게이트웨이를 통한 사전 매핑 신호 모니터 구현. 승인된 장비에서 원본 도구와 대조하고 네이티브 상태 및 다축 모니터를 추가해야 함 |
| 트레이스, 트리거와 수집, FFT·리플·기계 분석 | `SWPlus.Modules.Trace`, `SvTraceF7`, `SvRealTraceF7`, `SvEasyFFTF7`, `MECHAANA`·`RIPPLECOMPENSATION` 메뉴 | Help §7.10.5–6, §7.10.10 및 실제 SigmaWin+ 파일에서 CSV 그래프와 File-Spec 17 단일 축 STD 식별. 일반 CSV는 열 지정으로 가져오기 | 다채널 파일에서 선택 채널의 그래프, 평균·RMS·P-P, Hann FFT와 최대 성분 구현. 합성 신호의 주파수·진폭 검증 및 실제 STD 70개 파싱. 대응 CSV 2개와 전체 시간·샘플 일치. History에서 공통 채널을 겹치는 Overlap 구현. 실시간 수집, 위상·리플·공진 판정 미구현 |
| 게인·관성·오토튜닝, 제진·피드포워드·노치, 전후 비교 | `SWPlus.Modules.Tuning`, `SystemTuning`, `SvAdvTune2F7`, `SvTuningGuideF7`, `ADV_TUNE2`·`AATEX`·`DAMPING1/2`·`GAIN_SW` 메뉴 | 기종·펌웨어·부하가 식별된 모델과 측정 데이터 필요. 공통 엔진에서 시뮬레이션 가능 | 정규화 2차 모델의 스텝 응답·오버슈트·정착시간 비교 구현. 장비별 위치·속도 루프, 노치·제진·Bode, 원본 오토튜닝 및 AI 추천은 미구현 |
| 진단, 알람·알람 추적·해제, 옵션·Safety 모듈, 이상 감지 | `SvAlarmF7`, `SvAlarmTraceF7`, `AnomalyDetection`, `SafetyRelated`, `SOMPrmConfig`, 설치본 `Data/ErrorInfo` | 기록 분석은 공통 엔진. 리셋·장치 상태 변경은 장치 인터록과 공식 사양 필요 | 미구현. 먼저 승인된 오류 코드·이력 파일 형식, 다음으로 읽기 전용 진단과 원본 대조 |
| 원점·JOG·프로그램 JOG·테이블, 인코더, 오프셋, 보호, 재설정 | `JOGOPERATION`·`PRG_JOG`·`ORIGINSEARCH`·`IDX_*EDT` 등 메뉴, `SvJogF7`, `SvPrgJogF7`, `SWPlus.Modules.TableEdit` | 장비 모델·펌웨어·제약·현장 안전 기준. 움직임과 보호 관련 액션의 권한은 장치 쪽에서 집행 | 미구현. 프로젝트에서 장치 명령·쓰기·AI 제어를 노출하지 않음 |
| AI 분석·진단·추천·보고서 | 신규 기능. 원본의 `Assistant` 항목은 이름·모듈 존재까지 확인 | 파형·모델·파라미터·알람과 권한 있는 매뉴얼. 측정/계산/문서/추론의 출처 구분 | 직접 호출 가능한 Dart 분석·시뮬레이션 엔진 구현. LLM 연동, RAG, 추천/자동 최적화, 보고서는 미구현 |

## 데이터 및 코드 의존성

- `SWPlus`의 View/ViewModel 및 WPF 리소스, `Infrastructure`의 Windows IPC·UI 호출, 제공된 `Project/Servo/Connect` 복원 파일의 관리·네이티브 경계 흔적을 확인했다. PE 플래그만으로 C++/CLI 호출 규약이나 DLL 간 실행 순서를 확정할 수 없다.
- `00_Inventory/SigmaWinPlus7_Phase4_Analysis.md`는 `YedbaseF7`의 MFC DAO 타입과 MDB 경로, `YedbGetUParaInfo`·`YedbGetAlarmInfo` 등 네이티브 Export를 기록한다. 설치본에서 MDB/ACCDB 실파일을 찾지 못했다. 물리 스키마나 데이터, MDB 변환과 재배포 권한은 확인되지 않았다.
- 설치본 `License`의 공개 구성요소 고지 파일을 식별했다. 고지 파일에서 독점 DLL·DB·제품 데이터 사용 또는 재배포 허가가 확인된 것은 아니다. 이번 변경은 공급된 CSV와 독립 Dart 구현을 사용하며 원본 바이너리·디컴파일 소스·장비 XML을 앱에 넣지 않았다. 배포 전에는 CSV를 포함하여 배포 권한을 별도로 확인한다.
- 공개 기능 범위는 [Yaskawa SigmaWin+ Ver.7 기능 소개](https://www.yaskawa.com/products/motion/sigma-7-servo-products/software-tools/sigmawin-plus-7)에서 교차 확인했다. 특정 Σ-X 모델의 수치 한계 근거로 사용하지 않았다.

## 설치본 메뉴 ID 색인

다음 표는 세 XML의 고유 메뉴 ID를 빠짐없이 기록한다. 대소문자가 다른 ID는 그대로 남겼다. 같은 이름의 메뉴가 모델이나 연결 경로별로 제공되는지는 원본 실행 검증이 필요하다.

### `Data/Home/HomeItems.xml` (12개)

- `Online`, `Offline`, `OpenProjectFile`, `OpenDataFile`, `SaveOverWrite`, `SaveAs`, `LangSetting`, `SupportModel`
- `Help`, `Version`, `UserLogin`, `UserDataSetting`

### `Data/ModuleFunctions.xml` (51개)

- `USER_WIZARD`, `Parameter`, `USERCONST_CONVERT`, `ABSENCODER`, `MULCHANGE`, `MOTOR_SCALE`, `POLEDET`, `ZEROPOS`
- `AXISNAME`, `ADJ_ANALOG`, `ADJ_MONITOR`, `ADJ_MOTOR`, `ORIGINSEARCH`, `RSLVLSET`, `DET_VIB`, `PASSWORD`
- `SRESET`, `JOGOPERATION`, `PRG_JOG`, `INERTIAIDENTIFY`, `ADV_TUNE2`, `AATEX`, `ONE_PARA`, `DAMPING1`
- `DAMPING2`, `GAIN_SW`, `RIPPLECOMPENSATION`, `USERCONST_DIRECT`, `MECHAANA`, `EASY_FFT`, `SystemTuning`, `PRODUCTINFO`
- `Monitor`, `LIFE_ASSESSMENT`, `TRACE`, `REALTRACE`, `ALARM`, `OPTION_CLEAR`, `MON_SETTING`, `CDOMonitor`
- `VIB_MON`, `IDX_SERCMD_MON`, `SOMALARM_CLEAR`, `MOTOR_SERVO`, `TUNINGGUIDE`, `IDX_IDXEDT`, `IDX_ZONEEDT`, `IDX_JOGEDT`
- `GAINTUNING`, `AUTOINERTIA`, `MPMLINKRESET`

### `Data/Function/ModuleFunctions.xml` (46개)

- `USER_WIZARD`, `Parameter`, `USERCONST_CONVERT`, `Assistant`, `ABSENCODER`, `MULCHANGE`, `MOTOR_SCALE`, `POLEDET`
- `ZEROPOS`, `AXISNAME`, `ADJ_ANALOG`, `ADJ_MONITOR`, `ADJ_MOTOR`, `ORIGINSEARCH`, `RSLVLSET`, `DET_VIB`
- `PASSWORD`, `SRESET`, `JOGOPERATION`, `PRG_JOG`, `TUNINGGUIDE`, `RIPPLECOMPENSATION`, `USERCONST_DIRECT`, `MECHAANA`
- `EASY_FFT`, `ProductInfo`, `Monitor`, `LifeAssessment`, `TRACE`, `REALTRACE`, `ALARM`, `ALARMTRACE`
- `MOTOR_ALARM_CLEAR`, `SigmaLinkII`, `IDX_IDXEDT`, `IDX_ZONEEDT`, `IDX_JOGEDT`, `CDOMonitor`, `MultiTuning`, `SystemTuning`
- `AnomalyDetection`, `VIB_MON`, `IDX_SERCMD_MON`, `MOTOR_SERVO`, `GAINTUNING`, `AUTOINERTIA`
