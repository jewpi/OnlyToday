# data/ — 오늘만 데이터 파이프라인

6개 소스에서 기간 한정 콘텐츠를 수집해 통합 스키마로 정규화·검증·저장한다.
서빙 API(`api/`)는 이 파이프라인이 만든 SQLite를 읽기 전용으로 사용한다.

**담당**: 한창우 · **일지**: [docs/개발일지.md](docs/개발일지.md)

## 소스 (6개)

| 소스 | 방식 | 카테고리 | 건수(9/17) | 비고 |
|---|---|---|---|---|
| tourapi | 공공 API (JSON) | 축제 | 727 | 시작일 -180일부터 넓게 수집. `detailCommon2`로 공식 홈페이지·개요 보강 |
| kopis | 공공 API (XML) | 공연 | 4,405 | 좌표 없음 → 공연장명 지오코딩. `tags[0]`=장르. D-7 이내 상세 API로 예매처(relates) 보강 |
| culture_exhibit | 공공 API (XML) | 전시 | 385 | 원본 9,600 → 스냅샷 중복·아카이브 제거 → 386 |
| univ20 | 웹 크롤링 | 팝업·전시·축제 | 108 | robots.txt 전체 Allow 확인. 사실 정보만, 0.7s 지연 |
| manual | CSV 수동 등록 | 스포츠 | 139 | KBO 78 + K리그1 25 + K리그2 36 (전국 37개 구장). KBO robots 차단·K리그 약관으로 자동 수집 기각 |
| astro | 공공 API (XML) | 천문 | 18 | 별도 테이블 `astro_events` (좌표·기간 개념 없음) |

보강: 카카오 로컬(지오코딩, DB 캐시) · OpenWeather(날씨 판정, `weather_verdict` 배치) · link_scheme(예매처 https 호스트별 확인, 팀원 작성)

## 구조

data/
├── main.py # 배치 진입점: 수집 → 검증 → 저장 → 날씨 판정
├── demo.py # 서빙 로직 미리보기 (터미널)
├── report.py # 품질 리포트: 격리율·채움률·재고·수집 이력
├── config.py # .env 로딩, DB 경로, KST 기준일(today_kst)
├── run_pipeline.bat # Windows 로컬 배치용 (서버는 systemd 타이머)
├── manual_events.csv # 수동 등록 데이터 (스포츠 홈경기)
├── collectors/ # 소스별 수집기 (BaseCollector 상속)
├── enrichers/
│ ├── geocoder.py # 카카오 지오코딩 + geocode_cache
│ └── weather/ # judge.py(판정 규칙) · verdict.py(배치) · openweather.py
├── schemas/event.py # ★ 통합 Event 스키마 (Tier 1/2/3) + Category 10종
├── validators/validate.py # 비즈니스 규칙 검증 → 격리
├── storage/db.py # SQLite: events / quarantine / collect_log / geocode_cache / weather_verdict / astro_events
├── scripts/ # 일회용 진단 도구 (check_*.py, clean_manual.py)
├── db/ # onlytoday.db (git 제외)
└── logs/ # 배치 로그 (git 제외)


## 실행

```bash
# 반드시 data/ 안에서 (config 가 실행 위치 기준으로 db/ 를 찾는다)
cd data
pip install -r requirements.txt     # Windows 는 tzdata 포함 (ZoneInfo 의존)
cp .env.example .env                # 키 6개 입력

python main.py                      # 수집 배치 (3~5분) — 마지막에 날씨 판정 배치 포함
python demo.py                      # 오늘부터!/오늘만!/오늘만?/오늘 밤 하늘
python report.py                    # 소스별 격리율 · 필드 채움률 · 수집 이력
python -m collectors.univ20         # 수집기 단독 테스트
python -m scripts.check_quarantine  # 진단 스크립트
```

- 서버(EC2)에서는 `onlytoday-collect.timer` 가 매일 04:00 KST 에 `main.py` 를 실행한다 (infra/README.md)
- **data/ 를 고쳐 푸시했으면 EC2 에서 `git pull` 이 필요하다** — 배치는 체크아웃을 직접 실행

## 데이터 흐름

Collector.fetch_raw() → to_event() → Event 스키마 검증
├─ 통과 → events 테이블 upsert (event_id = "소스:원본ID")
└─ 실패 → quarantine (원본 + 사유, sha256 지문으로 중복 방지)
좌표 없는 소스 → 카카오 지오코딩 (geocode_cache: 성공·실패 모두 캐시)
마지막에 weather_verdict 배치 → 야외 행사의 "오늘만?" 판정 저장


## 백엔드 계약 — 변경 전 백엔드에 먼저 알린다

`api/` 가 의존하는 인터페이스. 여기 적힌 것은 **이름을 바꾸거나 없애지 않는다** (추가는 자유).

| 항목 | 위치 | 사용처 |
|---|---|---|
| Category 한글 값 10종 (전시·공연·축제·천문·스포츠·팝업스토어·대학축제·관광지·문화시설·기타) | `schemas/event.py` | `api/mapping.py` 앱 카테고리 변환 |
| `tags[0]` = KOPIS genrenm | `collectors/kopis.py` | 뮤지컬 분리 |
| `events` 컬럼 (`SELECT *` 사용) | `storage/db.py` | 컬럼 추가 OK, 변경·삭제 금지 |
| `payload` JSON 키 동결: `location_name` `address` `source_url` `booking_info` `tags` `image_url` | Event → payload | 카드 표시·필터·포스터 |
| `payload.raw_data` 내 보강 필드: `homepage` `overview` (tourapi) / `relates` `sty` (kopis) / `kfes_ok` (tourapi) | 수집기 상세 호출 | 공식 링크·예매처 목록 (아직 API 미소비 — 사용 시 통보) |
| `astro_events`: `locdate` `seq` `event` `event_time` | `collectors/astro.py` | 오늘 밤 하늘 |
| `weather_verdict`: `event_id` `base_date` `is_last_chance` `reason` | `enrichers/weather/verdict.py` | 오늘만? 섹션 |

서빙 정책 (api/service.py 와 일치):
- **오늘만!** = `end_date == 오늘` AND `booking_info != '공연완료'` (당일 행사 포함)
- **오늘부터!** = `start_date == 오늘` AND `end_date > 오늘` (오늘만!과 상호배타)
- **오늘만?** = weather_verdict 에서 `is_last_chance = 1` (야외: 축제·관광지·스포츠·대학축제)

### 링크(source_url) 등급

| 등급 | 뜻 | 해당 |
|---|---|---|
| A+ 공식 | 행사 주최 공식 사이트 | tourapi `homepage` 있는 건 |
| A 상세 | 소스 사이트의 행사 상세 페이지 | kopis (`mt20Id`+`menuId`), tourapi kfes(`cmsCntntsId`, kfes_ok), univ20 |
| B 검색 | 행사를 찾을 수 있는 결과 페이지 | tourapi kfes 미등록(네이버 검색), 전시 URL 없는 건(문화포털 검색) |
| C 출처 | 소스 대문·일정 페이지 | manual (KBO/K리그 일정 페이지) |
| X 깨짐 | 빈 화면·404 | **0건** (9/11 기준) |

원칙: X를 0으로, C를 B 이상으로. `image_url`은 전부 https (안드로이드 평문 차단 대응). 예매처 링크는 `link_scheme.py`가 호스트별 https 지원 확인 후 승격.

### 소스 간 중복

- 실측(9/17): 진행 중 tourapi 297건 × kopis 2,582건, 제목 유사도·날짜 겹침·좌표 1km 기준 → **후보 2건(0.07%)**. 둘 다 축제 성격 공연이 양쪽에 등록된 케이스
- 처리 방침: 비율이 극소라 자동 병합 로직 대신 **카테고리 우선 규칙**(축제 유지, 공연 측 `dedup_group_id`로 묶어 숨김) 권고. 소스 내 중복은 event_id upsert로 차단
- 점검: `scripts/check_duplicates.py`

- 수동 데이터(manual)는 표기 통일 필수 — 팀명 띄어쓰기 차이(`울산 HD` vs `울산HD`)가 event_id를 갈라 중복 생성. `scripts/sync_manual.py`로 CSV↔DB 동기화