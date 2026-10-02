# 콘텐츠 리뷰

상세 화면 상단 포스터·제목 아래에 **소개 | 리뷰** 전환이 있다. 리뷰 탭은
평균 별점과 개수, 내 리뷰 쓰기 칸, 다른 사람들의 리뷰 순으로 보인다.

## 규칙

- 한 사람이 한 콘텐츠에 리뷰 **하나**. 다시 저장하면 고쳐지고(수정됨 표시),
  삭제는 내 것만 된다.
- 별점 1~5 필수, 글은 300자까지 선택.
- 로그인하지 않아도 남길 수 있다. 그때는 기기 식별자(`device-…`)로 저장되고
  화면에는 서버가 정한 `익명 xxxx` 로 보인다. 로그인 사용자는 닉네임과 프로필
  사진으로 보인다. 로그인 전에 익명으로 쓴 리뷰는 로그인 뒤 계정 리뷰와 별개다.
- 응답에는 작성자 식별자를 넣지 않는다. 요청한 사람의 것인지 `mine` 만 준다.

## API

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/api/v1/contents/{contentId}/reviews?userId=device-…` | 목록·요약. 내 리뷰가 있으면 맨 앞, `mine` 에도 따로. |
| PUT | `/api/v1/contents/{contentId}/reviews` | 쓰기·고치기. 본문 `{"userId": "device-…", "rating": 4, "body": "…"}`. 로그인 세션(Bearer)이 있으면 `userId` 는 무시하고 계정으로 저장. |
| DELETE | `/api/v1/contents/{contentId}/reviews?userId=device-…` | 내 리뷰 삭제. |

세 요청 모두 갱신된 목록(`ReviewListOut`)을 돌려준다.

```json
{
  "items": [{"id": "3f9a…", "nickname": "진영", "profileImageUrl": null,
             "rating": 4, "body": "빛이 정말 예뻤어요",
             "createdAt": "2026-09-22T05:10:00+00:00",
             "updatedAt": "2026-09-22T05:10:00+00:00", "mine": true}],
  "count": 1,
  "averageRating": 4.0,
  "mine": {"…": "위 항목과 같음"}
}
```

- 식별자(세션 또는 `device-` userId)가 없으면 쓰기·삭제는 401. 읽기는 누구나.
- 별점 범위·글 길이를 벗어나면 422.
- 저장 위치: `INTERACTION_DB` 의 `content_reviews` 테이블(`api/reviews.py`).

## 신고

남의 리뷰 카드 오른쪽 위 깃발 버튼으로 신고한다. 서로 다른 세 사람이 신고하면
남에게는 숨겨지고 쓴 사람에게만 보인다. 자세한 규칙은 `docs/MEETUPS.md` 의
신고 절과 같다(`POST /api/v1/reports`, `targetType: review`).

## 앱

- `lib/models/content_review.dart` 모델, `lib/services/reviews_controller.dart`
  상태(상세 화면이 열릴 때 로드, 탭 라벨 개수와 탭 본문이 공유),
  `lib/screens/detail/review_tab.dart` 화면.
- 상세 화면 아래 고정 행동 줄(길찾기·원문)이 있으므로 리뷰 폼은 스크롤해
  올려서 쓴다. 본문 아래 여백이 그만큼 잡혀 있다.

## 테스트

- `api/test_reviews.py`: 익명 upsert, 계정 닉네임·정렬, 내 것만 삭제, 401/422,
  콘텐츠별 격리.
- `FE_APP/test/review_test.dart`: 첫 리뷰 작성 → 내 리뷰 전환, 남의 리뷰 표시와
  평균 갱신, 삭제 확인 대화상자, 서버 장애 시 다시 시도, 날짜 표기.

## 닉네임

마이 탭 프로필 옆 연필로 표시 이름을 정한다(2~12자, '익명'으로 시작 불가).
`PUT /api/v1/profile` `{"userId","nickname"}`, `GET /api/v1/profile?userId=`.
계정 사용자는 `users.nickname` 이 바뀌고 `nickname_custom` 이 켜져 다음 로그인의
소셜 닉네임으로 덮이지 않는다. 비로그인은 `anonymous_profiles` 에 기기별로 둔다.
바꾼 이름은 이미 남긴 리뷰·모집 참여·메시지에도 함께 반영된다(`api/profiles.py`).
앱은 `lib/services/profile_store.dart` 에 이름을 두고, 로그인·로그아웃 뒤 서버
식별자가 바뀌면 다시 올린다.
