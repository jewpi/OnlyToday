# 콘텐츠별 Gemini 대체 포스터

원본 `image_url`이 없는 진행 중·예정 콘텐츠만 Gemini 이미지 API로 한 번
생성하고 서버 볼륨에 캐시한다. 추천 요청 도중에는 Gemini를 호출하지 않는다.
원본 이미지가 있으면 항상 원본을 우선하며, 생성 실패 또는 키 미설정 시 앱에
포함된 카테고리 대체 이미지가 계속 표시된다.

## 설정

GitLab CI/CD 변수 또는 서버 환경에 다음 값을 넣는다.

- `GMS_API_KEY`: SSAFY GMS에서 발급한 키. 마스킹·보호 변수로 등록한다.
- `GMS_GEMINI_BASE_URL`: 기본 `https://gms.ssafy.io/gmsapi/generativelanguage.googleapis.com`
- `GMS_IMAGE_MODEL`: GMS에서 이미지 출력이 확인된 `gemini-2.5-flash-image`
- `POSTER_MAX_PER_DAY`: 하루 최대 생성 **시도** 수. 기본 10
- `POSTER_MAX_PER_RUN`: 6시간 주기 한 번의 최대 시도 수. 기본 5

API 키는 Flutter의 `secrets.json`에 넣지 않는다. 키는 `poster-worker`
컨테이너에만 주입되고 이미지 생성 요청도 서버에서만 발생한다.

## 동작

1. `poster-worker`가 원본 이미지 없는 유효 콘텐츠를 우선순위대로 찾는다.
2. 제목·카테고리·장소로 세로 2:3, 1K JPEG 일러스트를 생성한다.
3. `/state/posters`와 `generated_posters` 테이블에 저장한다.
4. 추천 API가 `imageUrl`과 `isAiGenerated: true`를 반환한다.
5. 앱은 생성 이미지에 `AI` 표시를 붙인다.

콘텐츠 제목이 바뀌면 제목 해시가 달라져 옛 이미지를 재사용하지 않는다.
실패한 콘텐츠는 6시간 이내 재시도하지 않고, 모든 시도는 일일 제한에 포함한다.

## 서버에 들어가지 않고 진단

워커는 별도 컨테이너라 로그를 보려면 서버 셸이 필요하다. 대신 워커가 한 주기마다
마지막 결과를 `worker_status` 테이블(공유 상태 DB)에 남기고, `GET /api/v1/health` 가
그대로 돌려준다. 키 값은 저장하지 않는다.

```json
"generatedPostersTotal": 0,
"contentBlurbsTotal": 0,
"posterWorker": {"ranAt": "…", "keyConfigured": false, "candidates": 0,
                 "attempted": 0, "generated": 0, "note": "GMS_API_KEY 없음"},
"blurbWorker":  {…}
```

- `posterWorker` 가 `null` → 워커 컨테이너가 한 번도 돌지 않았다(컨테이너 확인).
- `keyConfigured: false` → 배포 환경(GitLab CI 변수 또는 `infra/.env`)에 `GMS_API_KEY` 가 없다.
- `attempted > 0` 인데 `generated == 0` → 키는 있으나 GMS 호출이 실패한다. `note` 에 마지막 오류.
- `candidates > 0`, `attempted == 0` → 일일 상한(`POSTER_MAX_PER_DAY`)에 이미 닿았다.

## 비용 없이 후보 확인

서버 또는 로컬에서 Gemini를 호출하지 않고 대상을 확인한다.

```bash
cd api
python poster_worker.py --dry-run
```

키를 설정한 뒤 제한된 한 주기만 실행하려면 `--once`를 사용한다.
