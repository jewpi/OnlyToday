# infra — 서버 운영

EC2 한 대에서 서빙 API와 CI 러너를 함께 돌린다.

```
                          ┌──────────────── EC2 ────────────────┐
  GitLab                  │                                     │
  lab.ssafy.com ◄─────────┤ GitLab Runner (shell, ec2-shell)    │
   (아웃바운드만)           │   ├─ FE_APP 변경  → APK 빌드         │
                          │   └─ api·data·infra → 서버 재배포     │
                          │                                     │
                          │ nginx  :80 → :443 (Let's Encrypt)   │
  앱 ─── HTTPS :443 ──────┤   ├─ /api/  → 127.0.0.1:8000        │
   oneulman.duckdns.org   │   ├─ /apk/  → /srv/onlytoday/apk    │
                          │   └─ 그 외  → 404                    │
  팀원 폰 ─ APK 다운로드 ───┤                                     │
                          │ Docker                              │
                          │   onlytoday-api  127.0.0.1:8000     │
                          │        └─ /srv/onlytoday/db (ro)    │
                          │                                     │
                          │ systemd 타이머                       │
                          │   duckdns-update (IP → DNS, 5분)     │
                          │   onlytoday-collect (수집, 매일 04:00) │
                          │   onlytoday-weather (날씨 판정 배치)   │
                          │   certbot (인증서 갱신)               │
                          └─────────────────────────────────────┘
```

인바운드는 `80`·`443`·`22` 만 연다 (`ufw`). SSAFY 보안그룹이 80·443·8080 을
열어주는 것을 실측으로 확인했고, 막고 있던 것은 호스트의 `ufw` 였다.

### 주소를 어떻게 고정했나

**DuckDNS 무료 서브도메인**을 쓴다. 도메인을 사지 않았고, 소셜 로그인 1회로
`oneulman.duckdns.org` 를 발급받았다. 진짜 도메인 이름이므로 Let's Encrypt 가
정식 인증서를 발급해준다.

핵심은 **이름과 IP 가 분리된다**는 점이다. EC2 를 정지 후 시작하면 공인 IP 가
바뀌는데(재부팅은 무관), 이름은 그대로이므로 **인증서도 앱도 손댈 필요가 없다.**
`duckdns-update.timer` 가 5분마다 현재 IP 를 DuckDNS 에 알려 DNS 가 자동으로
따라간다. IP 변경이 무중단으로 자체 복구된다.

여기까지 두 단계를 거쳤다.

| 단계 | 주소 | 문제 |
|---|---|---|
| cloudflared quick tunnel | `*.trycloudflare.com` | 재시작마다 URL 변경 |
| sslip.io | `3-38-255-52.sslip.io` | 이름에 IP 가 박혀 IP 변경 시 주소가 깨짐 |
| **DuckDNS (현재)** | `oneulman.duckdns.org` | — |

sslip.io 는 이름 안의 IP 를 그대로 돌려주는 공개 DNS 로, 계정 없이 즉시 쓸 수
있어 처음 HTTPS 를 세우는 데 유용했다. 다만 **그 이름을 인증서에 남겨두면
IP 가 바뀔 때 그 이름의 검증이 실패해 인증서 전체 갱신이 깨진다.** 90일 뒤
조용히 만료되는 형태로 드러나므로 이름을 하나로 정리했다.

터널은 쓰지 않는다 (`cloudflared-onlytoday` 는 `disable` 상태, 유닛 파일은
남겨둠 → `sudo systemctl enable --now cloudflared-onlytoday` 로 되살릴 수 있다).

## 구성 요소

| 이름 | 형태 | 역할 |
|---|---|---|
| `nginx` | systemd | 외부 HTTPS 노출 · 리버스 프록시 · APK 배포 |
| `onlytoday-api` | Docker (compose) | FastAPI 서빙 API |
| `gitlab-runner` | systemd | CI 잡 실행 |
| `onlytoday-collect.timer` | systemd | 수집 파이프라인 (매일 04:00 KST) |
| `onlytoday-weather.timer` | systemd | 날씨 판정 배치 (하루 2회) |
| `certbot.timer` | systemd | 인증서 자동 갱신 |
| `duckdns-update.timer` | systemd | 공인 IP 를 DuckDNS 에 반영 (5분마다) |
| `/srv/onlytoday/app` | 호스트 디렉터리 | **CI 가 배포한 수집 코드 + venv.** 타이머가 여기를 본다 |
| `/srv/onlytoday/db` | 호스트 디렉터리 | SQLite. 체크아웃과 분리 |
| `/srv/onlytoday/apk` | 호스트 디렉터리 | CI 가 빌드한 APK. nginx 가 노출 |
| `/srv/onlytoday/secrets` | 호스트 디렉터리 | 키스토어 · DuckDNS 토큰 · `data.env` (chmod 600) |

## 일상 작업

```bash
# 서버 재배포 (CI 가 자동으로 하는 것과 동일)
cd infra && docker compose up -d --build

# 상태 / 로그
docker compose ps
docker compose logs -f api
sudo tail -f /var/log/nginx/onlytoday.access.log

# 응답 확인 — 컨테이너 직접
curl -s http://127.0.0.1:8000/api/v1/health | python3 -m json.tool

# 응답 확인 — nginx + TLS 경유 (실제 앱이 타는 경로)
# EC2 는 자기 공인 IP 로 자기를 못 부른다(하어핀 불가). 이름만 빌려 쓴다.
curl -s --resolve oneulman.duckdns.org:443:127.0.0.1 \
  https://oneulman.duckdns.org/api/v1/health | python3 -m json.tool

# nginx 설정 바꾼 뒤
sudo nginx -t && sudo systemctl reload nginx

# 인증서 상태
sudo certbot certificates
systemctl list-timers certbot.timer

# DuckDNS 이름이 현재 IP 를 가리키는가
dig +short @1.1.1.1 oneulman.duckdns.org      # 로컬 리졸버는 음성 캐시가 낄 수 있다
curl -s https://api.ipify.org; echo           # 실제 공인 IP — 위와 같아야 한다
sudo journalctl -u duckdns-update.service -n 5 --no-pager -o cat
```

## 개발용 시드 데이터

수집기는 API 키 6개를 요구한다. 키가 준비되기 전에도 앱 연동을 진행할 수 있게
시드 스크립트를 둔다. 파이프라인이 돌면 실데이터로 덮인다.

```bash
DB_PATH=/srv/onlytoday/db/onlytoday.db ../.venv/bin/python ../api/seed_dev.py
```

## 최초 설치

```bash
# 1. CI 빌드 도구 (Flutter · Android SDK · JDK · sqlite3)
sudo bash infra/scripts/install-build-tools.sh

# 2. Docker
sudo apt-get install -y docker.io docker-compose-v2
sudo usermod -aG docker gitlab-runner     # CI 배포 잡이 docker 를 쓴다

# 3. infra/.env
cp infra/.env.example infra/.env

# 4. 인바운드 개방 — SSAFY 보안그룹은 이미 80/443 을 열어두고 있고,
#    막고 있는 것은 호스트의 ufw 다. 80 은 인증서 갱신에도 필요하다.
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp

# 5. DuckDNS 이름 + IP 자동 갱신 타이머
#    https://www.duckdns.org 에서 소셜 로그인 후 이름을 add 하고 token 을 받는다.
#    토큰은 그 계정의 DNS 를 조작할 수 있는 자격증명이므로 파일로만 둔다.
sudo mkdir -p /srv/onlytoday/secrets && sudo chown ubuntu:ubuntu /srv/onlytoday/secrets
umask 077 && printf '%s' '<TOKEN>' > /srv/onlytoday/secrets/duckdns-token.txt
chmod 600 /srv/onlytoday/secrets/duckdns-token.txt
infra/scripts/duckdns-update.sh                  # 즉시 1회 갱신 + 확인
sudo cp infra/systemd/duckdns-update.{service,timer} /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now duckdns-update.timer

# 6. nginx + 인증서
sudo apt-get install -y nginx certbot python3-certbot-nginx
sudo cp infra/nginx/onlytoday.conf /etc/nginx/sites-available/onlytoday
sudo rm -f /etc/nginx/sites-enabled/default
sudo ln -sf /etc/nginx/sites-available/onlytoday /etc/nginx/sites-enabled/onlytoday
sudo nginx -t && sudo systemctl reload nginx    # apt 가 이미 nginx 를 띄워놨다.
                                                # enable --now 는 no-op 이라 reload 필수.
# 리허설을 먼저 돌린다. Let's Encrypt 는 발급 횟수를 제한하므로,
# 실패 요인이 있으면 실제 발급 전에 걸러내야 한다.
sudo certbot certonly --nginx --dry-run -d oneulman.duckdns.org \
  --agree-tos --register-unsafely-without-email --non-interactive
sudo certbot --nginx --cert-name oneulman.duckdns.org -d oneulman.duckdns.org \
  --agree-tos --register-unsafely-without-email --redirect --non-interactive

# 7. APK 배포 디렉터리 (CI 가 쓴다)
sudo mkdir -p /srv/onlytoday/apk
sudo chown gitlab-runner:gitlab-runner /srv/onlytoday/apk

# 8. 수집 · 날씨 판정 타이머
sudo cp infra/systemd/onlytoday-collect.{service,timer} /etc/systemd/system/
sudo cp infra/systemd/onlytoday-weather.{service,timer} /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now onlytoday-collect.timer onlytoday-weather.timer
```

## 외부 노출 (nginx + HTTPS)

```
공개 주소   https://oneulman.duckdns.org
설정        /etc/nginx/sites-available/onlytoday
인증서      /etc/letsencrypt/live/oneulman.duckdns.org/
접근 로그   /var/log/nginx/onlytoday.access.log
```

| 경로 | 대상 |
|---|---|
| `/api/` | `127.0.0.1:8000` (컨테이너) — IP 당 초 10회 제한, burst 20 |
| `/apk/` | `/srv/onlytoday/apk` — 디렉터리 목록 + APK 다운로드 |
| 그 외 | `404` |

그 외를 404 로 막는 이유: 인증 없는 공개 서버라 디렉터리 구조나 에러 상세가
그대로 정찰 정보가 된다. `server_tokens off` 로 nginx 버전도 숨긴다.

### APK 배포

CI 의 `build-apk` 잡이 빌드한 APK 를 `/srv/onlytoday/apk` 에 복사한다.
팀원은 **GitLab 로그인 없이** 폰 브라우저로 바로 받아 설치할 수 있다.

```
https://oneulman.duckdns.org/apk/oneulman-latest.apk     ← 링크가 바뀌지 않는다
https://oneulman.duckdns.org/apk/                        ← 버전별 목록
```

`oneulman-latest.apk` 는 버전 파일의 **하드링크**라 용량을 두 배 쓰지 않는다.
APK 한 개가 50MB 이므로 버전별 파일은 최근 5개만 남기고 지운다.
디렉터리 소유자는 `gitlab-runner` 다 (CI 가 써야 하므로). GitLab artifacts
경로는 그대로 살아있으니, 이 복사가 실패해도 배포 수단이 사라지지는 않는다.

### 앱 업데이트 알림 (latest.json)

```
https://oneulman.duckdns.org/apk/latest.json
```

안드로이드는 **스토어를 거치지 않은 앱을 스스로 업데이트할 수 없다.** 설치는
항상 사용자가 눌러야 한다. 그래서 앱이 시작할 때 이 파일을 읽어 자기
`versionCode` 와 비교하고, 서버 값이 더 크면 다운로드 링크를 안내한다.

**서버 코드가 필요 없다.** nginx 가 `/apk/` 를 이미 서비스하므로 CI 가 파일만
놓으면 된다. `build-apk` 잡이 APK 를 복사한 뒤
`infra/scripts/write-apk-manifest.py` 로 생성한다.

```json
{
  "versionCode": 12,          // = CI_PIPELINE_IID. 빌드마다 자동 증가
  "versionName": "1.0.0",     // apkanalyzer 로 APK 에서 추출
  "commit": "c793a066",
  "branch": "dev",
  "notes": "커밋 제목 → 릴리스 노트로 노출",
  "builtAt": "2026-09-08T16:16:27+09:00",
  "apkBytes": 49611468,
  "downloadUrl": "https://oneulman.duckdns.org/apk/oneulman-latest.apk"
}
```

`versionCode` 를 파이프라인 번호로 쓰는 덕에 비교 기준이 저절로 생긴다.
`pubspec.yaml` 의 `+1` 을 손으로 올릴 필요가 없다.

nginx 에 **전용 location** 을 둔 이유가 두 가지다.

- `/apk/` 의 `types` 블록이 `apk` 만 지정하므로 json 이 octet-stream 으로 나간다
- `Cache-Control: no-cache` 가 필요하다 — 새 빌드가 올라갔는데 앱이 캐시된 옛
  매니페스트를 읽으면 업데이트 알림이 **아예 뜨지 않는다**

생성 스크립트를 별도 파일로 뺀 이유: `.gitlab-ci.yml` 의 블록 스칼라 안에
파이썬을 인라인으로 넣을 수 없다. YAML 블록은 내용을 들여써야 하는데 파이썬
최상위 문장은 들여쓸 수 없다. 시도하면 `could not find expected ':'` 로 깨진다.

수동 생성(예: CI 없이 시딩할 때):

```bash
APK=/srv/onlytoday/apk/oneulman-latest.apk
CI_PIPELINE_IID=12 VERSION_NAME=1.0.0 APK_BYTES=$(stat -c%s "$APK") \
CI_COMMIT_SHORT_SHA=$(git rev-parse --short HEAD) \
  python3 infra/scripts/write-apk-manifest.py > /tmp/latest.json
sudo install -o gitlab-runner -g gitlab-runner -m 644 \
  /tmp/latest.json /srv/onlytoday/apk/latest.json
```

### 인증서 갱신

`certbot.timer` 가 하루 2회 확인하고 만료 30일 전부터 갱신한다. 갱신은 nginx
authenticator 로 80번 포트를 쓰므로 **`ufw` 의 80 허용을 닫으면 갱신이 깨진다.**

```bash
sudo certbot renew --dry-run      # 실제 갱신 경로 리허설
```

CI 의 `deploy-server` 잡이 매 배포마다 nginx 상태와 인증서 남은 일수를 확인하고,
14일 이하면 `WARN` 을 출력한다.

## 앱 서명 (릴리스 키스토어)

> **상태: 적용 완료 (2026-09-11).** CI 변수 4개 등록 + `dev` protected branch
> 지정이 끝났고, 파이프라인 45부터 공개 APK 가 릴리스 키로 서명된다.
> 카카오·구글 로그인 동작 확인됨. 아래는 그 구조에 대한 설명이다.

> **현재 상태: 비활성.** 소셜 로그인을 배제하고 개발하는 동안은 릴리스 서명이
> 필수가 아니다. CI 는 릴리스 키가 "있으면 쓰고, 없으면 디버그 키" 로 빌드한다.
> 로그인을 붙이는 시점에 아래 CI 변수 4개만 등록하면 즉시 활성화된다.
> 그때 `build-apk` 의 `rules` 도 `dev`/`master` 로 제한해야 한다
> (Protected 변수는 보호된 브랜치의 잡에만 전달되기 때문).

안드로이드는 서명 없는 APK 설치를 거부한다. Flutter 는 개발 편의로 **디버그 키**를
자동 생성해 쓰는데, 이 키는 `~/.android/debug.keystore` 라서 **머신마다 다르다.**
카카오·구글 로그인은 "등록된 서명 지문을 가진 앱만" 허용하므로, 디버그 키로 가면
빌드한 사람의 폰에서만 로그인이 된다. 그래서 팀 공용 릴리스 키를 하나 쓴다.

### 키스토어 위치와 지문

키스토어는 레포에 **없다.** 서버 밖·git 밖에 둔다.

```
/srv/onlytoday/secrets/oneulman-release.jks      키스토어 (chmod 600)
/srv/onlytoday/secrets/keystore-password.txt     비밀번호
/srv/onlytoday/secrets/keystore.base64           CI 변수용 base64 (1줄)
```

콘솔 등록용 값 (비밀이 아니다 — 인증서 공개 정보):

| 항목 | 값 |
|---|---|
| alias | `oneulman` |
| 유효기간 | 2026-09-08 ~ 2054-01-24 |
| SHA-1 | `B6:81:45:E6:57:5E:D2:88:98:63:72:B0:2A:18:25:98:A4:CD:B6:87` |
| SHA-256 | `BC:BF:5D:85:03:1A:B4:FD:54:94:BC:D6:DD:EC:33:FF:CA:54:E6:AD:9C:2A:7F:71:81:BC:52:C6:B8:ED:0C:E0` |
| 카카오 키 해시 | `toFF5lde0oiYY3KwKhglmKTNtoc=` |

지문을 다시 뽑는 명령:

```bash
SEC=/srv/onlytoday/secrets; PW=$(cat $SEC/keystore-password.txt)
keytool -list -v -alias oneulman -keystore $SEC/oneulman-release.jks -storepass "$PW" | grep -E 'SHA1:|SHA256:'
keytool -exportcert -alias oneulman -keystore $SEC/oneulman-release.jks -storepass "$PW" | openssl sha1 -binary | openssl base64
```

### GitLab CI 변수 4개

**스크립트로 한 번에 끝낼 수 있다.** 변수 등록과 `dev` 보호는 한 세트라
(둘 중 하나만 하면 아무 효과가 없다) 같이 처리한다.

```bash
# GitLab → 프로필 → Preferences → Access Tokens → scope: api
GITLAB_TOKEN=glpat-xxxx bash infra/scripts/gitlab-setup.sh --dry-run   # 미리보기
GITLAB_TOKEN=glpat-xxxx bash infra/scripts/gitlab-setup.sh             # 실행
```

끝나면 토큰은 삭제해도 된다. 아래는 UI 로 직접 할 때의 내용이다.

Settings → CI/CD → Variables. **4개 모두 Protected 로 등록한다.**

| Key | Type | 옵션 | 값 출처 |
|---|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | **File** | Protected | `cat /srv/onlytoday/secrets/keystore.base64` |
| `ANDROID_KEYSTORE_PASSWORD` | Variable | Protected + Masked | `cat /srv/onlytoday/secrets/keystore-password.txt` |
| `ANDROID_KEY_ALIAS` | Variable | Protected | `oneulman` |
| `ANDROID_KEY_PASSWORD` | Variable | Protected + Masked | 위 비밀번호와 동일 |

`ANDROID_KEYSTORE_BASE64` 가 File 타입인 이유: File 변수는 값을 임시파일에 쓰고
**그 경로**를 환경변수에 넣어준다. 3KB 짜리 base64 를 명령줄에 올리지 않아도 되고,
Masked 는 길이·개행 제약 때문에 어차피 걸리지 않는다.

Protected 를 거는 이유와 그 부작용: Protected 변수는 **보호된 브랜치의 잡에만**
전달된다. 그래서 `dev` 를 protected branch 로 지정해야 한다. 지정하지 않으면
변수를 등록해도 dev 빌드에 전달되지 않아 계속 디버그 서명이 나온다.
Protected 를 풀면 누구든 기능 브랜치에 `echo $ANDROID_KEYSTORE_PASSWORD` 잡을
추가해 키를 빼낼 수 있다.

보호하되 **푸시 권한은 Developer 로 열어둔다** (`push_access_level=30`).
보호 여부와 푸시 권한은 별개 설정이라, 팀원이 dev 에 푸시하는 흐름은 그대로다.

`build-apk` 자체는 **모든 브랜치에서 돈다** — 컴파일이 되는지는 알아야 한다.
제한한 것은 공개 배포뿐이다 (`/srv/onlytoday/apk` 와 `latest.json` 갱신은
`dev`/`master` 에서만). 기능 브랜치 APK 는 잡의 artifacts 로 받는다.

기능 브랜치 빌드는 러너의 디버그 키로 서명되므로 소셜 로그인이 거부된다.
그 브랜치에서도 로그인을 테스트하려면 러너 디버그 지문을 콘솔에 함께 등록한다.

```
러너 디버그 SHA-1   CB:C1:03:45:DD:EE:54:A3:61:98:0E:96:96:E4:F1:13:1C:CC:96:11
러너 카카오 키 해시  y8EDRd3uVKNhmA6WluTxExzMlhE=
```

### 노트북에서 릴리스 빌드하려면

`FE_APP/android/key.properties` 를 만든다 (`key.properties.example` 복사).
이 파일과 `*.jks` 는 `.gitignore` 처리되어 있다.
재료가 없으면 빌드는 되지만 디버그 키로 서명되고 Gradle 이 경고를 출력한다.

### CI 가 하는 일

1. CI 변수 4개가 **모두 있으면** 디코드해 `FE_APP/android/oneulman-release.jks` 로 씀.
   하나라도 없으면 건너뛰고 디버그 키로 진행 (로그에 어느 쪽인지 남긴다)
2. `flutter build apk --release`
3. `apksigner verify --print-certs` 로 서명 SHA-1 을 **항상 로그에 출력**.
   릴리스 키를 주입했는데 지문이 다르면 잡을 실패시킨다
4. `after_script` 에서 jks 삭제 — 셸 러너의 빌드 디렉터리는 잡이 끝나도 남는다

3번을 항상 찍는 이유: 로그인이 붙은 뒤 "이 폰만 로그인 실패" 를 조사할 때
제일 먼저 확인해야 하는 값이다.

### 분실 시 복구 불가

안드로이드는 **같은 키로 서명된 업데이트만** 기존 앱 위에 설치를 허용한다.
키를 잃으면 이미 설치된 앱을 영구히 업데이트할 수 없다. 백업 2곳 이상:

- GitLab CI 변수 (`ANDROID_KEYSTORE_BASE64`) — 사실상 1차 백업
- 개인 비밀번호 관리자 / 개인 드라이브 — **서버 밖**

EC2 가 날아가도 복구되는 위치에 최소 1부가 있어야 한다.

## 수집 파이프라인 (매일 04:00 KST)

### 코드는 어디서 오나

```
개발자 푸시 (dev/master)
   └→ deploy-server 잡
        ├→ rsync  data/  →  /srv/onlytoday/app/data      ← 타이머가 보는 곳
        ├→ requirements.txt 바뀌었으면 venv 갱신
        ├→ 임포트 확인 (실패하면 배포 중단)
        └→ docker compose up   (서빙 API)
```

**개발자 체크아웃(`/home/ubuntu/S15P21C104`)은 더 이상 배치에 쓰이지 않는다.**
거기서 뭘 하든 새벽 배치에 영향이 없다. 반대로, 거기서 고친 것은 푸시해야
반영된다.

예전에는 타이머가 그 체크아웃을 직접 가리켰다. 그래서 팀원이 수집기를 고쳐
푸시해도 EC2 에서 손으로 `git pull` 하기 전까지 옛 코드가 돌았고, 실제로 두 번
어긋났다 (이미지 https 정규화, `source_url` 템플릿). 양쪽 다 "코드는 고쳤는데
서버 데이터는 그대로" 로 나타나서 원인을 찾는 데 시간이 걸렸다.

API 키는 코드와 같이 배포하지 않는다. `/srv/onlytoday/secrets/data.env` 에 두고
systemd 가 `EnvironmentFile` 로 주입한다 (`.env` 는 rsync 에서 제외). 배포
디렉터리는 `gitlab-runner` 소유라, 거기에 키를 두면 소유자와 관리 주체가 갈린다.

첫 배포 전이면 `ConditionPathExists` 로 타이머가 그냥 건너뛴다. 빈 디렉터리를
보고 이상하게 실패하지 않는다.

```bash
# 배포 상태 확인
ls -l /srv/onlytoday/app/data/main.py
sudo journalctl -u onlytoday-collect -n 30 --no-pager
```

### 왜 매일 돌려야 하나

행사 데이터를 갱신한다. **돌리지 않으면 앱이 조용히 낡는다.** 한 번만 수집한
상태에서 방치하면 종료된 행사만 남고 새로 열리는 행사는 들어오지 않는다.

```
2026-09-08 기준 활성 이벤트가 며칠 뒤 몇 건 남는가 (수집을 안 할 경우)
  오늘 3,034  →  7일후 2,442  →  14일후 1,910  →  30일후 1,419
```

`onlyToday` 섹션은 '오늘 끝나는 행사', `fromToday` 는 '오늘 시작하는 행사' 라
신규 유입이 끊기면 두 섹션이 먼저 비어간다.

### 호출량 — 매일 돌려도 안전한 근거

수집기는 모두 **페이지 단위로만** 가져오고 이벤트당 추가 호출이 없다.

| 소스 | 1회 실행 호출 수 | 성격 |
|---|---|---|
| kopis | 3,155 ÷ 100 ≈ 32 | 공공 API |
| tourapi | 645 ÷ 100 ≈ 7 | 공공 API |
| culture_exhibit | 383 ÷ 100 ≈ 4 | 공공 API |
| KASI 천문 | 2 (이번 달 + 다음 달) | 공공 API |
| Kakao 지오코딩 | 신규 장소만 (캐시 1,049건 적재됨) | REST API |
| univ20 | 목록 + 상세 약 150 | **웹 스크레이핑** |

공공 API 는 보통 일 1,000건 이상 허용하므로 여유가 크다. `univ20` 만 API 가
아니라 `univ20.com` 을 긁는다 — 요청 사이 0.7초 대기가 들어가 있지만, 전체
행사의 2.5%(78건)를 위해 매일 150 페이지를 긁는 구조다. 부담이 되면 이 수집기만
주별로 떼는 것을 고려한다.

### 실행

```bash
# 수동
cd ~/S15P21C104/data && ../.venv/bin/python main.py

# 자동
systemctl list-timers onlytoday-collect.timer
sudo journalctl -u onlytoday-collect.service -n 50 --no-pager

# 수집 이력 (소스별 성공/실패)
sudo sqlite3 -readonly /srv/onlytoday/db/onlytoday.db \
  "SELECT source, MAX(started_at), success_cnt, failed_cnt FROM collect_log GROUP BY source;"
```

`main.py` 는 마지막에 날씨 판정 배치를 호출하므로, 이 실행만으로 수집과 판정이
함께 끝난다. 04:00 에 수집하고 05:30 에 날씨 배치를 또 돌리는 이유는 **예보가
하루 중에도 갱신되기 때문**이다.

## 날씨 판정 배치 (weather_verdict)

'혹시 오늘?' 섹션은 **날씨 때문에 오늘이 실질적으로 마지막 기회인 야외 행사**를
보여준다. 이 판정을 요청 시점에 하면 안 되므로 배치가 미리 계산해 테이블에 넣고,
서빙 API 는 JOIN 한 번으로 읽는다.

### 판정 규칙

`data/enrichers/weather/judge.py` — 오늘부터 종료일(예보 한계 D+4)까지 하루씩
관람 가능 여부를 매기고, **가능한 날이 오늘 하나뿐일 때만** 승격한다.

```
관람 가능  =  비/눈 없음 AND 최고기온 < 35도 AND 최저기온 > -12도
```

야외 판정 대상은 `OUTDOOR_CATEGORIES = {축제, 관광지}`. 실제 데이터에 `관광지`
카테고리는 없어서 사실상 `축제`(활성 267건)가 전부다. 공연·전시·팝업은 실내로
간주해 API 를 아예 부르지 않는다.

### 호출량

OpenWeather provider 는 좌표를 0.1도(약 11km)로 반올림해 `lru_cache` 하고 한 번
호출에 5일치를 받는다. 따라서 **실제 호출 수 = 대상 행사의 격자 개수**다.

```
2026-09-08 기준  대상 15건 → 격자 12개 → 호출 12회
```

무료 티어(월 100만 호출) 대비 무시할 수준이다.

### 실행

```bash
# 수동
cd ~/S15P21C104/data && ../.venv/bin/python -m enrichers.weather.verdict

# 자동 (systemd 타이머, 하루 2회 05:30 / 12:30 KST)
systemctl list-timers onlytoday-weather.timer
journalctl -u onlytoday-weather.service -n 20
```

하루 2회인 이유: 판정은 `base_date`(오늘, KST) 기준이라 날이 바뀌면 무효다.
12:30 실행은 오전에 갱신된 예보를 반영한다. `Persistent=true` 라서 EC2 를 껐다
켜서 실행을 놓쳤으면 부팅 후 즉시 한 번 돌린다.

전체 수집 파이프라인(`python main.py`)도 마지막에 이 배치를 호출하므로,
수집 직후 새 행사가 판정 없이 남는 일은 없다.

### `is_last_chance = 0` 도 저장한다

"왜 이 행사는 카드로 안 떴나" 를 조사할 때, **판정을 안 한 것**과 **판정
결과가 아니었던 것**을 구분할 수 있어야 한다. 판정 근거 문자열이 그 답이다.

```bash
sudo sqlite3 -readonly /srv/onlytoday/db/onlytoday.db \
  "SELECT e.title, w.is_last_chance, w.reason
     FROM weather_verdict w JOIN events e ON e.event_id = w.event_id
    WHERE w.base_date = date('now','+9 hours');"
```

## 알려진 함정

**인증서에 여러 이름을 담으면 갱신이 한 덩어리로 실패한다.** certbot 은 갱신
시 인증서에 담긴 **모든 이름**을 검증한다. 하나라도 우리를 가리키지 않게 되면
갱신 전체가 실패하고, 증상은 90일 뒤 만료로 앱 전체가 죽는 형태로 나타난다.
그래서 IP 에 묶인 `sslip.io` 이름을 인증서에서 뺐다. 이름은 하나로 유지한다.

**DuckDNS 토큰은 자격증명이다.** 그 계정의 모든 서브도메인 DNS 를 바꿀 수 있다.
`/srv/onlytoday/secrets/duckdns-token.txt` (chmod 600) 에만 두고 git 에 넣지
않는다. `duckdns-update.sh` 는 토큰을 명령줄 인자로 넘기지 않는다 — argv 는
`ps` 로 보이므로 `curl -K -` 로 표준입력으로 전달하고, 실패 시 URL 이 섞인
에러가 journald 에 남지 않도록 curl 의 stderr 를 버리고 응답 본문으로만
판정한다.

**격리(quarantine) 테이블은 실행마다 중복이 쌓인다 — 였다.** 파이프라인이 매일
돌면 같은 불량 레코드가 매번 다시 격리되어, 코드 주석이 말하는 "소스별 결측률
지표" 가 실행 횟수만큼 부풀려진다(실측: 1회 재실행에 93행 → 186행). 지금은
`(source, raw_data)` 의 sha256 지문에 유니크 인덱스를 걸고 `INSERT OR IGNORE`
로 넣는다. 지문 계산은 `sort_keys=True` 로 한다 — 파싱 순서에 따라 dict 순서가
달라지면 같은 레코드가 다른 지문을 갖게 되어 중복 제거가 무력해진다.
`db.get_conn()` 의 `_migrate()` 가 기존 DB 를 자동으로 올리고 이미 쌓인 중복을
정리한다(가장 작은 id 를 남겨 최초 격리 시각을 보존).

**DNS 음성 캐시 때문에 방금 만든 이름이 안 보일 수 있다.** 등록 전에 조회하면
리졸버가 NXDOMAIN 을 캐시한다. duckdns.org 의 SOA 최소 TTL 은 600초라 최대
10분간 이 서버에서만 해석이 안 된다. 인증서 발급에는 영향이 없다 —
Let's Encrypt 는 자기 쪽 리졸버로 조회한다. 급하면
`sudo resolvectl flush-caches` 를 하되 업스트림(AWS VPC 리졸버) 캐시는
비울 수 없으므로 기다리는 것이 확실하다.

**안드로이드는 평문 HTTP 를 조용히 차단한다.** 에러도 없이 실패하므로
`http://<EC2 IP>:8000` 은 앱에서 쓸 수 없다. 반드시 `https://` 주소를 쓴다.

**`ufw` 의 80 허용을 닫으면 인증서 갱신이 깨진다.** certbot 이 nginx
authenticator 로 80번을 쓰기 때문이다. 갱신 실패는 조용히 진행되다가 만료
시점에 앱 전체가 죽는 형태로 드러난다. 443 만 열면 안 된다.

**`apt install nginx` 는 nginx 를 이미 띄워놓는다.** 그래서 설정을 바꾼 뒤
`systemctl enable --now nginx` 를 해도 아무 일이 일어나지 않는다(이미 active 라
no-op). 메모리에는 기본 설정이 남아 `/` 가 200, `/api/` 가 404 로 나오는
증상이 생긴다. 설정 변경 뒤에는 반드시 `sudo nginx -t && sudo systemctl reload
nginx` 를 한다.

**GitLab Runner shell executor 는 `.bash_logout` 때문에 모든 잡이 실패한다.**
Ubuntu 기본 `.bash_logout` 이 `clear_console` 을 호출하는데 tty 가 없으면 종료코드
1 을 반환하고, 이 값이 잡의 종료코드를 덮어쓴다. 증상은
`prepare environment: exit status 1`. `install-build-tools.sh` 0단계가 처리한다.

**날씨 판정을 요청 시점에 계산하면 안 된다.** `judge_last_chance()` 는 야외 행사
1건당 최대 5일치 예보를 조회한다. 야외 50건이면 요청 1번에 외부 API 250회다.
배치가 `weather_verdict` 테이블에 미리 채우고 API 는 읽기만 한다.

**`date.today()` 는 쓰지 않는다.** EC2 는 UTC 다. KST 00:00~09:00 접속자가 전날
결과를 보게 된다. `datetime.now(ZoneInfo("Asia/Seoul")).date()` 를 쓰고, 모든
응답에 `baseDate` 를 넣어 회귀를 화면에서 바로 발견할 수 있게 한다.

**예보 실패가 "날씨 좋음"으로 위장된다.** `get_forecast()` 가 `None` 을 반환하면
그 날을 '가능'으로 간주하는데, API 쿼터 소진·키 만료로 전부 `None` 이 되면
"모든 날 가능 → 승격 0건" 이 되어 정상과 구별되지 않는다. 그래서 예보를 하나도
못 받은 경우는 `"예보 없음 — 판정 불가"` 로 따로 기록하고, 배치가 그 비율을
`WARN` 으로 출력한다. 승격 0건이 며칠 이어지면 이 경보를 먼저 확인한다.

**KASI 천문현상은 절반이 '관측 대상'이 아니다.** `합삭`(달이 안 보이는 날),
`유(留)`(겉보기 운동이 멈추는 순간), `근지점/원지점`(거리 극값)은 눈으로 볼 것이
없다. 필터가 없으면 '합삭'이 "오늘 밤 관측" 배지를 달고 홈 화면에 뜬다.
`api/service.py` 의 `_ASTRO_NOT_OBSERVABLE` 가 걸러낸다. 또한 `03:13` 처럼 이미
지난 시각의 오늘 현상은 제외하고, 06시 이전 현상은 '오늘 밤' 이 아니라
'오늘 새벽' 으로 표기한다.

**배치와 서빙 API 의 코드 출처가 다르다.** 서빙 API 는 CI 가 러너 체크아웃
(`/home/gitlab-runner/builds/...`) 에서 Docker 이미지를 빌드해 배포한다. 반면
날씨 배치 타이머는 `/home/ubuntu/S15P21C104/data` 를 직접 실행한다. 따라서
**`data/` 를 고쳐 푸시했으면 EC2 에서 `git pull` 을 해야 배치에 반영된다.**
API 만 바뀌고 배치는 옛 코드로 도는 상태가 될 수 있다.
