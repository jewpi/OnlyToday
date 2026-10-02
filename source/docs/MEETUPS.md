# 동행 모집 (같이 갈 사람 찾기)

상세 화면의 **소개 | 리뷰 | 동행** 세 번째 탭. 그 콘텐츠에 대한 "같이 갈 사람"
모집 글만 보인다. 별도 커뮤니티 탭은 두지 않았다. 사용자가 적을 때 빈 화면이
크게 보이지 않고, 콘텐츠 단위로 모집이 쪼개져 덜 어색하기 때문이다.

## 규칙

- 모집 글은 짧다. **인원 2~4명(올린 사람 포함)**, **만날 시간·장소 한 줄(60자)**,
  **한마디(100자, 선택)**.
- 올린 사람이 첫 참여자다. 한 사람은 한 콘텐츠에 모집 글을 하나만 올린다.
- 다른 사람은 "참여하기"로 들어오고, 인원이 차면 "마감"으로 보인다. 참여는
  취소할 수 있고, 올린 사람이 나가면 글이 닫히며 대화도 함께 지워진다.
- **콘텐츠 종료일이 지나면 목록에서 사라진다.** 앱이 콘텐츠의 종료일을 함께
  보내고 서버는 `end_date >= 오늘(KST)` 인 글만 돌려준다. 종료일이 없는 콘텐츠
  (천문 등)는 그날 하루짜리로 본다. 서버는 일주일 지난 글을 지울 수 있다
  (`meetups.purge_expired`).
- 로그인하지 않아도 되며, 그때는 기기 식별자로 저장되고 `익명 xxxx` 로 보인다.
  로그인 사용자는 닉네임·사진으로 보인다(리뷰와 같은 방식).
- 응답에 사용자 식별자는 넣지 않는다. 요청한 사람 기준의 `mine`(내가 올림),
  `joined`(참여 중), `full` 만 준다.

## 방 대화 (1단계)

참여자만 들어가는 그룹 대화. **실시간 연결과 알림은 없다.** 앱이 4초마다 서버가
알려준 시각(`serverTime`) 이후의 새 글만 당겨 온다. 화면을 보고 있을 때만
갱신되며, 화면 위에 그 점을 적어 두었다. 보낸 글은 서버 응답을 바로 붙여 다음
폴링을 기다리지 않는다. 메시지는 300자까지.

## API

| 메서드 | 경로 | 설명 |
|---|---|---|
| GET | `/api/v1/contents/{contentId}/meetups?userId=` | 열려 있는 모집 글 목록(새 글 위) |
| POST | `/api/v1/contents/{contentId}/meetups` | 글 올리기. `{"userId","capacity","meetAt","note","endDate"}` → 201 + 갱신된 목록 |
| POST | `/api/v1/meetups/{id}/join?userId=` | 참여. 찼으면 409 |
| DELETE | `/api/v1/meetups/{id}/join?userId=` | 참여 취소. 올린 사람이면 글 닫힘 |
| GET | `/api/v1/meetups/{id}/messages?userId=&after=` | 대화. 참여자 아니면 403 |
| POST | `/api/v1/meetups/{id}/messages` | 보내기. `{"userId","body"}` → 201 |

로그인 세션(Bearer)이 있으면 `userId` 는 무시하고 계정으로 처리한다. 식별자가
없으면 401, 값이 규칙을 벗어나면 422.

저장: `INTERACTION_DB` 의 `meetups`, `meetup_members`, `meetup_messages`
(`api/meetups.py`). 마이그레이션 없이 첫 접근 때 만든다.

## 앱

- `lib/models/meetup.dart`, `lib/services/meetups_controller.dart`(목록·쓰기·참여),
  `lib/services/meetup_chat_controller.dart`(폴링), `lib/screens/detail/meetup_tab.dart`,
  `lib/screens/detail/meetup_chat_screen.dart`.
- 내가 올렸거나 참여 중인 글이 있으면 위에 "방 열기" 배너가 뜨고 새 모집 버튼은
  숨는다(한 콘텐츠에 하나만).

## 신고

신고는 방 안에서 한다. 오른쪽 위 깃발이 모집 글 신고(내가 올린 글의 방에는
없음), 남의 말풍선을 길게 누르면 메시지 신고다. 목록 카드에는 신고 버튼을 두지
않았다(리뷰는 카드의 깃발, 시트는 같다). 사유는 스팸·광고 / 욕설·비방 / 부적절한 내용 / 기타, 설명 200자
선택. `POST /api/v1/reports` `{"userId","targetType":"meetup|meetup_message|review",
"targetId","reason","detail"}`. 같은 사람의 재신고는 하나로 친다.

운영자가 없으므로 **서로 다른 세 사람이 신고하면 목록에서 자동으로 숨긴다**
(`reports.HIDE_THRESHOLD`). 원본은 지우지 않고, 쓴 사람(모집 글은 참여자)에게는
그대로 보인다. health 의 `reportsTotal` 로 누적 수를 본다. 저장:
`content_reports` 테이블(`api/reports.py`).

## 다음 단계로 미룬 것

- 실시간(WebSocket), 안 읽은 개수, 푸시 알림(FCM). 채팅을 "채팅답게" 만드는
  부분이며, 지금 컨테이너 한 대 구성에서는 별도 작업이 필요하다.
- 차단(특정 사용자 숨기기)과 운영자 화면. 지금은 신고 누적 자동 숨김만 있다.

## 테스트

- `api/test_meetups.py`: 올리기·중복 방지, 참여·마감·재참여, 취소·닫기, 종료일
  경과, 참여자만 대화·after 폴링, 계정 닉네임, 검증.
- `FE_APP/test/meetup_test.dart`: 글 올리기 → 내 모집 → 방 대화·폴링, 남의 글
  참여·취소·마감 표시.
