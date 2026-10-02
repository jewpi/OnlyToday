# 백엔드 → 프론트 연동 안내

작성 2026-09-08 · 백엔드/CI 담당

---

## 요약

서버가 **외부에서 바로 쓸 수 있는 상태**로 떠 있습니다. 고정 HTTPS 주소이고,
실제 수집 데이터 4,320건(활성 3,093건)이 들어 있습니다. 앱에서 주소만 넣으면
바로 붙습니다.

```
https://oneulman.duckdns.org
```

- 인증 없음 (소셜 로그인은 이번 범위에서 제외)
- 정식 Let's Encrypt 인증서 → 안드로이드가 그냥 신뢰합니다
- 주소는 고정입니다. EC2 IP가 바뀌어도 5분 안에 자동으로 따라갑니다

바로 확인해 보세요.

```bash
curl https://oneulman.duckdns.org/api/v1/health
```

---

## 1. 엔드포인트 3개

### `GET /api/v1/recommend`

홈 화면용. **세 섹션을 한 번에** 반환합니다. 요청을 3번 나누면 로딩이 3번
깜빡이므로 한 번에 주도록 만들었습니다.

| 파라미터 | 타입 | 설명 |
|---|---|---|
| `lat`, `lng` | double | 사용자 위치. **생략하면 서울시청 기준**이고 응답의 `origin.isDefault`가 `true`가 됩니다 |
| `radiusKm` | double > 0 | 활동 거리. 생략하면 제한 없음. **천문현상은 전국 공통이라 이 필터를 적용하지 않습니다** |
| `category` | string | 단일 카테고리 필터. enum name (아래 표). 모르는 값이면 **400** |
| `section` | string | 특정 섹션만 받고 싶을 때. `onlyToday`/`fromToday`/`maybeToday`. 생략하면 3개 모두 |
| `interests` | string | 관심 카테고리를 콤마로. 예: `exhibition,performance`. **필터가 아니라 가점·문구용**입니다 |

```
GET /api/v1/recommend?lat=37.5665&lng=126.9780&interests=exhibition,astronomy
```

기존 `GET /api/v1/recommendations`도 이전 앱 호환을 위해 같은 응답을 반환합니다.

실제 응답입니다 (섹션별 1건만 발췌).

```json
{
  "baseDate": "2026-09-08",
  "generatedAt": "2026-09-08T16:16:43.102579+09:00",
  "origin": { "lat": 37.5665, "lng": 126.978, "isDefault": false },
  "sections": {
    "onlyToday": [
      {
        "id": "kopis:PF299116",
        "title": "제20회 한국 교수 콰이어 정기 연주회",
        "category": "performance",
        "place": "연세대학교 백주년기념관",
        "distanceKm": 1.4,
        "section": "onlyToday",
        "reason": "오늘 하루만 열려요",
        "todayScore": 83,
        "startDate": "2026-09-08",
        "endDate": "2026-09-08",
        "badge": null,
        "isHighlighted": true,
        "sourceUrl": "https://www.kopis.or.kr/por/db/pblprfr/pblprfrView.do?mt20id=PF299116",
        "imageUrl": "https://www.kopis.or.kr/upload/pfmPoster/PF_PF299116_260821_154414.jpg"
      }
    ],
    "fromToday": [ /* 같은 형태 */ ],
    "maybeToday": [
      {
        "id": "astro:2026-09-09:1",
        "title": "달과 목성의 근접(0.8°)",
        "category": "astronomy",
        "place": "전국",
        "distanceKm": null,
        "section": "maybeToday",
        "reason": "천문을 좋아하고 9/9 03:13 관측 예정이에요",
        "todayScore": 74,
        "startDate": "2026-09-09",
        "endDate": null,
        "badge": "9/9 관측",
        "isHighlighted": true,
        "sourceUrl": null,
        "imageUrl": null
      }
    ]
  },
  "notes": ["오늘 천문현상 없음 — 이번 주 예정으로 대체 표시"]
}
```

### `GET /api/v1/meta/categories`

카테고리 칩 활성화 정보. **앱을 다시 배포하지 않아도** 이 응답만 바뀌면
칩 상태가 따라옵니다.

```json
[ { "category": "exhibition", "label": "전시", "hasData": true, "count": 78 }, ... ]
```

### `GET /api/v1/health`

서버 상태. 개발 중 문제 파악용입니다.

```json
{
  "status": "ok",
  "baseDate": "2026-09-08",
  "serverTimeKst": "2026-09-08T16:16:43+09:00",
  "dbReachable": true,
  "eventTotal": 4320,
  "eventActive": 3093,
  "weatherVerdictAvailable": true
}
```

---

## 2. 응답 규칙 — 파싱하기 전에 꼭 읽어주세요

**① 전부 camelCase입니다.** `distanceKm`, `todayScore`, `isHighlighted`,
`sourceUrl`, `baseDate`.

**② 카테고리·섹션 값은 앱 enum의 `name` 입니다.** 한글 라벨이 아닙니다.
`user_preferences.dart`가 `c.name`으로 저장하는 것과 맞췄습니다.

```
performance, exhibition, musical, popup, festival,
sports, nature, astronomy, localEvent
```

섹션도 같습니다 — `onlyToday`, `fromToday`, `maybeToday`.
(`section` 쿼리 파라미터는 `only_today` 같은 스네이크도 받아줍니다)

**③ null이 오는 필드가 있습니다.** Dart는 non-nullable 필드에 null이 오면
**파싱 시점에 크래시**하므로 아래 6개는 반드시 nullable로 선언해주세요.

| 필드 | null이 되는 경우 |
|---|---|
| `startDate` | 천문현상이 오늘인 경우 |
| `endDate` | 천문현상 (종료일 개념이 없음) |
| `badge` | 배지를 붙일 이유가 없는 일반 카드 |
| `sourceUrl` | 천문현상 (원문 링크가 없음) |
| `imageUrl` | 대학축제·천문현상·일부 팝업 (원본에 이미지가 없음) |
| `distanceKm` | 천문현상 (전국 공통 — 기준점이 없음) |

**④ `reason`은 그대로 화면에 찍으면 되는 완성된 문구입니다.**
2026-09-11에 두 가지를 고쳤습니다.

- 조사를 서버가 고릅니다. `"공연을(를) 좋아하고"` → `"공연을 좋아하고"`,
  `"전시를 좋아하고"`. 앱에서 후처리하지 마세요.
- 종료일 괄호를 뺐습니다. `"오늘 시작해요 (2026-09-10 종료)"` →
  `"오늘 시작해요"`. 종료일은 `endDate`로 따로 오니 배지에서 보여주세요.

최대 길이는 28자입니다 (이전 35자).

**⑤ `notes`는 사용자에게 보여줄 안내 문구입니다.** 배너나 토스트로 띄워주세요.
예: `"오늘 천문현상 없음 — 이번 주 예정으로 대체 표시"`.

**⑥ 이미지는 URL만 옵니다. 서버는 이미지를 저장하지 않습니다.**
`imageUrl`은 KOPIS·한국관광공사 등 **원본 사이트의 절대 URL**입니다. 서버가
내려받아 재호스팅하지 않으므로, 앱이 그 주소로 직접 받아야 합니다.

- 전부 `https://` 입니다. 안드로이드는 평문 HTTP를 차단하므로 수집 시점에
  정규화하고, 기존 데이터 3,222건도 일괄 변환했습니다. `http://`는 0건입니다.
- 채움률은 **전체 4,361건 중 4,223건(96%)** 입니다. 실제 추천 응답 기준으로는
  137건 중 126건에 이미지가 붙습니다.
- 원본 서버라 **느리거나 404가 날 수 있습니다.** `Image.network`를 그냥 쓰면
  회색 상자나 예외 아이콘이 그대로 노출됩니다. `errorBuilder`와
  `loadingBuilder`를 반드시 넣고, 실패 시 카테고리 아이콘 같은 플레이스홀더로
  대체해주세요. `cached_network_image` 패키지를 쓰면 캐싱까지 같이 해결됩니다.
- 포스터라 **세로 비율(약 2:3)이 많습니다.** 가로 썸네일에 넣으면 잘립니다.
- **원본은 무겁습니다.** 실측 (소스별 6건 샘플):

  | 소스 | 중앙값 | 최대 |
  |---|---|---|
  | kopis | 322KB | 2.2MB |
  | culture_exhibit | 422KB | 1.5MB |
  | tourapi | 60KB | 143KB |

  `onlyToday`만 69건입니다. 전부 원본 해상도로 받으면 수십 MB가 나가고
  셀룰러에서 체감이 매우 나빠집니다. `ListView.builder`로 **화면에 보이는
  것만 로드**하고, `memCacheWidth`로 디코딩 해상도를 카드 폭에 맞춰
  낮춰주세요. (서버 쪽 썸네일 리사이즈는 지금 범위에 없습니다. 필요하면
  말씀해주세요 — 백엔드에서 처리하겠습니다.)
- KOPIS URL은 `www.kopis.or.kr` → `kopis.or.kr` 로 **301 리디렉션**됩니다.
  둘 다 https라 그대로 따라가면 됩니다.

```dart
CachedNetworkImage(
  imageUrl: item.imageUrl!,           // null 체크 먼저
  fit: BoxFit.cover,
  placeholder: (c, _) => const ColoredBox(color: Color(0x11000000)),
  errorWidget: (c, _, __) => CategoryIcon(item.category),
)
```

**⑦ 천문현상은 `distanceKm`이 `null`입니다.** 전국 공통이라 기준점이
없습니다. `place`는 `"전국"`입니다. 앱이 nullable로 바꿔주셔서 2026-09-11부터
`0.0` 대신 `null`을 보냅니다 — `0.0km`로 찍혀 바로 앞 행사처럼 보이던 문제가
없어집니다. 거리 필터(`radiusKm`)에서도 제외되지 않습니다.

**⑧ `baseDate`를 화면 어딘가에 노출해두면 좋습니다.** 서버는 UTC로 도는데
'오늘'은 KST 기준으로 계산합니다. 이 값이 틀리면 날짜 관련 버그가 화면에서
바로 보입니다.

**⑨ 요청 속도 제한이 있습니다.** IP당 초 10회(버스트 20). 정상 사용에는
걸리지 않지만, 화면 이동마다 재요청하는 구조는 피해주세요.

---

## 3. 카테고리 11개 중 5개는 데이터가 0건입니다

| enum name | 라벨 | hasData | 활성 건수 |
|---|---|---|---|
| `performance` | 공연 | ✅ | 2,224 |
| `musical` | 뮤지컬 | ✅ | 483 |
| `festival` | 축제 | ✅ | 267 |
| `exhibition` | 전시 | ✅ | 78 |
| `popup` | 팝업 | ✅ | 41 |
| `astronomy` | 천문 | ✅ | 13 |
| `sports` | 스포츠 | ❌ | 0 |
| `nature` | 자연 | ❌ | 0 |
| `localEvent` | 지역행사 | ❌ | 0 |

수집기가 공연·축제·전시·팝업만 내보내기 때문입니다. **`hasData: false`인 칩은
"준비 중"으로 표시하거나 숨겨주세요.** 하드코딩하지 말고
`/api/v1/meta/categories`를 보고 판단해주시면, 나중에 수집기가 추가될 때
앱 수정 없이 자동으로 활성화됩니다.

**공연 계열(공연 + 뮤지컬)이 2,707건으로 전체의 87%입니다.** 홈 화면이 공연으로
도배될 수 있으니 섹션 내 다양성 처리가 필요할 수 있습니다. 뮤지컬은 KOPIS 장르가
'뮤지컬'인 공연을 따로 분류한 것이라 `performance`와 겹치지 않습니다.

---

## 4. `maybeToday` 섹션은 대부분 비어 있을 겁니다

'혹시 오늘?'은 **날씨 때문에 오늘이 실질적으로 마지막 기회인 야외 행사**를
보여줍니다. 판정 기준은 "오늘부터 종료일까지 중 관람 가능한 날이 오늘 하나뿐"
입니다.

원래 드문 조건이라, 날씨가 좋은 주에는 승격 0건이고 천문현상만 남습니다
(오늘도 1건). 버그가 아닙니다.

홈 화면 3개 섹션 중 하나가 상시 1건이면 화면이 비어 보일 텐데, 제 제안은
**승격 0건일 때 "오늘 날씨 좋은 야외 행사"로 대체 노출**하는 것입니다. 같은
데이터에 문구만 반대로 뒤집으면 됩니다. 섹션 의미가 바뀌는 일이라 기획과 합의가
필요하고, 정해지면 서버 작업 30분입니다.

---

## 5. 프론트에서 해야 할 일

### 우선순위 1 — API 연동

- [ ] `http` 패키지 추가 (`pubspec.yaml`)
- [ ] `bySection()`을 `Future`로 전환 (현재 동기 목킹)
- [ ] `HomeScreen`에 로딩 / 에러 / 재시도 상태 추가
- [ ] `RecommendationOut` 모델에 nullable 6개 반영 (2절 ③)
- [ ] 카드 이미지 연결 + 실패 플레이스홀더 (2절 ⑥)
- [ ] 천문현상 카드에서 거리 라벨 숨김 (2절 ⑦)
- [ ] `hasData: false` 칩 "준비 중" 처리 (3절)
- [ ] `notes` 배너 표시 (2절 ④)

### 우선순위 2 — 개발용 서버 주소 설정

마이 페이지에 **서버 주소 입력 필드**를 하나 두고 `shared_preferences`에
저장해주세요. 기본값은 위 운영 주소입니다.

지금 주소는 고정이지만, 로컬에서 서버를 띄워 테스트하거나 서버를 옮길 때
앱을 다시 배포하지 않아도 됩니다. 개발 중에 특히 편합니다.

### 우선순위 3 — 업데이트 알림 (아래 6절)

---

## 6. 앱 업데이트 알림 — 서버 준비 완료

### 왜 필요한가

안드로이드는 **플레이 스토어를 거치지 않은 앱을 스스로 업데이트할 수 없습니다.**
설치는 항상 사용자가 한 번 눌러야 합니다. 지금은 새 APK가 올라가도 폰이 그
사실을 알 방법이 없습니다.

그래서 **앱이 시작할 때 서버에 최신 버전을 물어보는** 방식으로 만들었습니다.
서버 쪽은 끝났고, 앱에서 읽어 비교만 해주시면 됩니다.

### 매니페스트

```
GET https://oneulman.duckdns.org/apk/latest.json
```

```json
{
  "versionCode": 12,
  "versionName": "1.0.0",
  "commit": "c793a066",
  "branch": "dev",
  "notes": "feat: nginx + Let's Encrypt 고정 HTTPS, APK 공개 배포, 날씨 판정 배치",
  "builtAt": "2026-09-08T16:16:27+09:00",
  "apkBytes": 49611468,
  "downloadUrl": "https://oneulman.duckdns.org/apk/oneulman-latest.apk"
}
```

CI가 APK를 빌드할 때마다 자동으로 갱신합니다. `Cache-Control: no-cache`가
붙어 있어 항상 최신을 읽습니다.

### 구현 방법

`versionCode`는 **CI 파이프라인 번호**라서 빌드마다 자동으로 증가합니다.
그래서 비교가 단순합니다.

```
1. package_info_plus 로 자기 buildNumber(= versionCode) 읽기
2. latest.json 의 versionCode 와 비교
3. 서버 값이 더 크면 다이얼로그:
     "새 버전이 있습니다 (1.0.0)"
     notes 를 릴리스 노트로 표시
     apkBytes 로 다운로드 용량 안내 (약 47MB)
4. [업데이트] 누르면 url_launcher 로 downloadUrl 열기
     → 브라우저가 받고, 사용자가 눌러 설치
```

필요한 패키지: `package_info_plus`, `url_launcher`.

**한계**: 앱을 **열어야** 알림이 뜹니다(푸시가 아닙니다). 앱을 열지 않은
사람에게는 업데이트가 급하지도 않으니 지금은 이걸로 충분하다고 봅니다.
나중에 Firebase를 붙이면 App Distribution으로 "앱을 안 열어도 알림"까지
됩니다.

---

## 7. APK 받는 곳

```
https://oneulman.duckdns.org/apk/oneulman-latest.apk   ← 링크가 바뀌지 않습니다
https://oneulman.duckdns.org/apk/                      ← 버전별 목록
```

**GitLab 로그인이 필요 없습니다.** 폰 브라우저로 열면 바로 받아 설치됩니다.
팀원에게 링크 하나 던지면 끝입니다. `dev`에 푸시할 때마다 CI가 빌드해서 같은
링크에 올립니다. (GitLab 파이프라인의 artifacts 경로도 그대로 살아 있습니다)

---

## 8. 로그인 — 동작 확인 완료 (2026-09-11)

**카카오·구글 로그인 모두 정상 동작합니다.** 더 할 일 없습니다.

무엇이 막혀 있었나: CI가 만든 APK가 **EC2 러너의 디버그 키**로 서명되고
있었습니다. 콘솔에는 릴리스 지문과 각 개발자 노트북 지문만 등록돼 있어,
러너 지문은 어디에도 없어 거부됐습니다(카카오 KOE009 / 구글 코드 10).
프론트 코드도 콘솔 설정도 멀쩡했고, **서명만 어긋나 있었습니다.**

해결: GitLab CI 변수 4개(`ANDROID_KEYSTORE_*`)를 등록하고 `dev` 를 protected
branch 로 지정했습니다. Protected 변수는 보호된 브랜치에만 전달되므로 이 둘은
한 세트입니다. 파이프라인 45부터 릴리스 키로 서명됩니다.

```
Signer #1 SHA-1  b68145e6575ed288986372b02a182598a4cdb687
Signer #1 DN     CN=oneulman, OU=SSAFY S15P21C104, O=SSAFY, L=Seoul, C=KR
패키지명          com.ssafy.onlytoday
```

### 설치할 때: 기존 앱을 먼저 지우세요

서명이 디버그 → 릴리스로 바뀌었습니다. 안드로이드는 서명이 다른 APK 의
덮어쓰기를 거부하므로, 지우지 않으면 `앱이 설치되지 않았습니다` 만 뜹니다.
원인을 알려주지 않아 헤매기 쉽습니다. 이 전환은 이번 한 번뿐입니다.

### 기능 브랜치 빌드는 여전히 로그인이 안 됩니다

`dev`/`master` 가 아닌 브랜치의 APK 는 릴리스 키를 받지 못해(Protected 변수)
러너 디버그 키로 서명됩니다. 그 브랜치에서도 로그인을 테스트하려면 러너 지문을
콘솔에 **추가로** 등록하세요. 콘솔은 지문 여러 개를 허용합니다.

```
러너 디버그 SHA-1   CB:C1:03:45:DD:EE:54:A3:61:98:0E:96:96:E4:F1:13:1C:CC:96:11
러너 카카오 키 해시  y8EDRd3uVKNhmA6WluTxExzMlhE=
```

등록하지 않아도 기능 브랜치 APK 로 UI 확인은 됩니다. 로그인만 안 됩니다.

### 콘솔에 등록된 릴리스 지문 (참고)

```
SHA-1          B6:81:45:E6:57:5E:D2:88:98:63:72:B0:2A:18:25:98:A4:CD:B6:87
SHA-256        BC:BF:5D:85:03:1A:B4:FD:54:94:BC:D6:DD:EC:33:FF:CA:54:E6:AD:9C:2A:7F:71:81:BC:52:C6:B8:ED:0C:E0
카카오 키 해시   toFF5lde0oiYY3KwKhglmKTNtoc=
```

### 패키지명을 먼저 확정해야 합니다

```
applicationId = "com.ssafy.onlytoday"     ← 확정 (커밋 100703d)
```

원래 Flutter 기본값 `com.example.oneulman_app` 이었고, `com.example.*` 는
구글 플레이 업로드가 거부되므로 반드시 바꿔야 했습니다. 프론트에서
`com.ssafy.onlytoday` 로 확정해 반영했습니다.

콘솔 등록은 **패키지명 + SHA-1 조합**입니다. 이제 패키지명이 고정됐으니
등록해도 됩니다. 지금 바꾸면 등록한 걸 전부 다시 해야 합니다.

---

## 9. 서버가 스스로 유지되는 부분

앱 개발 중에 서버가 낡거나 죽지 않도록 자동화해 뒀습니다.

| 주기 | 하는 일 |
|---|---|
| 매일 04:00 KST | 행사 데이터 수집 (안 하면 종료된 행사만 남습니다) |
| 05:30 / 12:30 KST | 날씨 판정 갱신 (예보가 하루 중에도 바뀝니다) |
| 5분 | 서버 IP를 DNS에 반영 (IP가 바뀌어도 주소 유지) |
| 하루 2회 | HTTPS 인증서 자동 갱신 |

`dev` 브랜치에 푸시하면 **서버는 자동 재배포**됩니다. 앱 재설치가 필요 없고,
API 응답만 바뀝니다. 앱(`FE_APP/`)을 바꿨을 때만 APK를 새로 받아야 합니다.

---

## 10. 막히면

- 서버가 죽은 것 같을 때: `GET /api/v1/health` 의 `status`, `dbReachable` 확인
- 응답이 이상할 때: `baseDate`가 오늘(KST)인지 확인
- API 형태를 바꿔야 할 때: 말씀해주세요. 앱 모델을 고치는 쪽보다 서버가
  맞춰주는 쪽이 대개 빠릅니다
