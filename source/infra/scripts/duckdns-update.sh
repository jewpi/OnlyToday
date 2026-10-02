#!/bin/bash
# ---------------------------------------------------------------------------
# DuckDNS 레코드를 현재 공인 IP 로 갱신한다.
#
# 왜 필요한가: EC2 를 정지 후 시작하면 공인 IP 가 바뀐다. 이름(oneulman.duckdns.org)
# 은 그대로이므로 인증서도 앱도 손댈 필요가 없지만, DNS 레코드는 새 IP 를
# 가리켜야 한다. 이 스크립트를 타이머로 5분마다 돌려 자동으로 따라가게 한다.
# ---------------------------------------------------------------------------
set -euo pipefail

DOMAIN="${DUCKDNS_DOMAIN:-oneulman}"
TOKEN_FILE="${DUCKDNS_TOKEN_FILE:-/srv/onlytoday/secrets/duckdns-token.txt}"

[ -r "$TOKEN_FILE" ] || { echo "FATAL: 토큰 파일을 읽을 수 없습니다: $TOKEN_FILE"; exit 1; }
TOKEN=$(cat "$TOKEN_FILE")
[ -n "$TOKEN" ] || { echo "FATAL: 토큰이 비어 있습니다"; exit 1; }

# 토큰을 명령줄 인자로 넘기지 않는다. argv 는 ps 로 다른 사용자에게 보인다.
# curl -K - 는 설정을 표준입력으로 읽으므로 토큰이 프로세스 목록에 남지 않는다.
#
# ip= 를 비워 보내면 DuckDNS 가 '요청이 온 IP' 를 그대로 기록한다.
# 우리가 공인 IP 를 알아내 보낼 필요가 없고, 그게 항상 정확하다.
RESP=$(printf 'url = "https://www.duckdns.org/update?domains=%s&token=%s&ip="\n' \
         "$DOMAIN" "$TOKEN" \
       | curl -sS --max-time 15 -K - 2>/dev/null || true)

# 실패 메시지에 URL 이 섞여 journald 에 토큰이 남는 일을 막기 위해
# curl 의 stderr 는 버리고 응답 본문만으로 판정한다.
case "$RESP" in
  OK)
    echo "DuckDNS 갱신 OK  ${DOMAIN}.duckdns.org  ($(date -Is))"
    ;;
  KO)
    echo "FATAL: DuckDNS 가 거부했습니다 (도메인 이름 또는 토큰이 틀림)"
    exit 1
    ;;
  *)
    echo "FATAL: DuckDNS 응답을 해석할 수 없습니다: '${RESP:-빈 응답}'"
    exit 1
    ;;
esac
