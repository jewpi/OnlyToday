# 말로 찾기 (STT 검색 + 문장 해석)

홈 오른쪽 위 돋보기 → 검색 화면. 입력 칸 오른쪽 마이크를 누르면 말로 찾는다.
검색 대상은 서버가 아니라 홈이 이미 받아 둔 **오늘의 추천** 이다.

## 동작

```
마이크 ─ 기기 내장 음성 인식(speech_to_text, ko_KR) ─▶ 문장
                                                      │
        1) 친 말 그대로 찾기 ── 낱말이 모두 들어 있는 항목이 있으면 끝
                                                      │ 없으면
        2) 앱 규칙 해석 ─────── 카테고리·키워드·거리로 바꿔 거른다
                                                      │ 아무 조건도 못 뽑으면
        3) 서버 해석 ─────────── POST /api/v1/search/intent (Gemini)
                                 키 없으면 understood:false → "알아듣지 못했어요"
```

예시

| 말한 문장 | 해석 | 결과 |
|---|---|---|
| 나는 오늘 뮤지컬이 보고싶어 | 카테고리 뮤지컬 | 오늘 추천 중 뮤지컬만 |
| 청계천 근처 축제 있어? | 축제 · '청계천' · 5km 이내 | 서울빛초롱축제 |
| 걸어서 갈 수 있는 전시 | 전시 · 2km 이내 | |
| 재즈 콘서트 보고 싶어 | 공연 · '재즈' | |
| 애들이랑 볼 만한 거 | 규칙으로는 조건 없음 → 서버 | Gemini 가 `exhibition` 등으로 구조화 |

규칙 해석기(`FE_APP/lib/services/search_intent.dart`)는 조사를 떼고(두 글자 이상
남을 때만), 주어·시점·바람·동행 표현을 버리고, 카테고리 말과 거리 말
(근처/가까운 5km, 걸어서/도보 2km, `N km`)을 조건으로 바꾼다. 남은 낱말이
키워드다. 서버 없이 즉시 돌므로 타이핑마다 다시 계산한다.

결과 위에 어떻게 읽었는지 보여준다. 규칙은 `축제 · '청계천'(으)로 찾았어요`,
서버는 `AI가 이해한 조건 · 전시`.

## 서버 엔드포인트

`POST /api/v1/search/intent`

```json
{"query": "애들이랑 볼 만한 거"}
```

```json
{"understood": true, "category": "exhibition", "keywords": [], "maxDistanceKm": null, "source": "gemini"}
```

- `category` 는 `mapping.APP_CATEGORIES` 중 하나 또는 null. 모델이 다른 값을
  내면 버린다. 키워드는 최대 5개·20자, 거리는 0 < km ≤ 100.
- `source`: `gemini` / `none`(GMS_API_KEY 없음) / `error`(모델 호출 실패).
  키가 없거나 실패해도 5xx 를 내지 않고 `understood:false` 로 답한다.
  앱은 그 경우 규칙 해석까지만으로 동작한다.
- 앱은 규칙이 못 푼 문장만 보내고, 같은 문장은 화면이 살아 있는 동안 한 번만
  묻는다. 타이핑 중에는 0.9초 멈춘 뒤에 보낸다.

환경 변수(api 서비스, `infra/docker-compose.yml`): `GMS_API_KEY`,
`GMS_TEXT_MODEL`(기본 gemini-2.5-flash), `GMS_GEMINI_BASE_URL`. 포스터·설명문
워커와 같은 키를 쓴다.

## 안드로이드 권한

`RECORD_AUDIO` 권한과 `android.speech.RecognitionService` 쿼리를 매니페스트에
넣었다. 처음 마이크를 누를 때 시스템 권한 창이 뜨고, 거부하면
"마이크를 쓸 수 없어요" 안내 후 글자 검색은 그대로 된다. 음성 인식은 기기의
구글 음성 서비스가 하므로 서버 비용이 없다. x86_64 에뮬레이터는 인식기가
없을 수 있어 실기기에서 확인한다.

## 테스트

- `FE_APP/test/search_intent_test.dart`: 규칙 해석·조건 적용·서버 응답 파싱.
- `FE_APP/test/search_test.dart`: 마이크 → 문장 → 카테고리 필터, 서버 폴백,
  키 없는 서버, 마이크 불가 안내.
- `api/test_search_intent.py`: 키 없으면 네트워크 없이 `understood:false`,
  모델 출력 검증, 엔드포인트 422/200.
