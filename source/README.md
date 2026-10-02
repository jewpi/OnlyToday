# S15P21C104 — 오늘만 (Only Today)

기간 한정 콘텐츠(전시·공연·축제·팝업·스포츠·천문)를 수집하고, 날씨를 결합해
"실질적 마지막 관람 기회"를 추천하는 서비스.

## 구조

| 폴더 | 역할 | 담당 | 문서 |
|---|---|---|---|
| `data/` | 데이터 수집 파이프라인 (6소스 → SQLite) | 한창우 | [data/README.md](data/README.md) |
| `api/` | 서빙 API (FastAPI, DB 읽기 전용) | 백엔드 | |
| `FE_APP/` | Flutter 앱 | 프론트 | [FE_APP/README.md](FE_APP/README.md) |
| `infra/` | EC2 운영 (nginx·HTTPS·systemd 타이머·CI) | 인프라 | [infra/README.md](infra/README.md) |
| `docs/` | 파트 간 연동 문서 | 공통 | [docs/BE_TO_FE.md](docs/BE_TO_FE.md) |

## 데이터 흐름

6소스 수집 (매일 04:00, systemd) → data/ 파이프라인 → SQLite (/srv/onlytoday/db)
↓ 읽기 전용
api/ (FastAPI) → 앱 (오늘만!/오늘부터!/오늘만?)


## 브랜치 규칙

- `master` 릴리즈 · `dev` 통합 · 파트별 작업 브랜치 → `dev`로 MR (리뷰어 1명, 승인 또는 24h 후 머지)
- 다른 파트 폴더를 수정할 땐 해당 담당자에게 먼저 알리고 리뷰어로 지정
- 서버 배포 주소: https://oneulman.duckdns.org (상세: infra/README.md)