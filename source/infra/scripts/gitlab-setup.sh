#!/usr/bin/env bash
# 릴리스 서명에 필요한 GitLab 설정을 한 번에 끝낸다.
#
#   1. CI 변수 4개 등록 (ANDROID_KEYSTORE_*)
#   2. dev 브랜치 보호 (Protected 변수가 전달되는 조건)
#
# 왜 스크립트인가
#   Protected CI 변수는 '보호된 브랜치' 에만 전달된다. 변수만 등록하고 dev 를
#   보호하지 않으면 dev 빌드는 계속 디버그 서명이고, 아무것도 달라지지 않는다.
#   두 가지가 한 세트라 같이 처리한다.
#
#   보호하되 푸시 권한은 Developer 로 열어둔다. 보호 여부와 푸시 권한은 별개
#   설정이라, 팀원이 dev 에 푸시하는 흐름은 그대로 유지된다.
#
# 사용법
#   GitLab → 우상단 프로필 → Preferences → Access Tokens
#     scope: api   (만료일은 짧게)
#   그 토큰으로:
#
#     GITLAB_TOKEN=glpat-xxxx bash infra/scripts/gitlab-setup.sh
#     GITLAB_TOKEN=glpat-xxxx bash infra/scripts/gitlab-setup.sh --dry-run
#
#   끝나면 토큰은 GitLab 에서 삭제해도 된다. 한 번만 쓰면 된다.
set -euo pipefail

HOST="${GITLAB_HOST:-https://lab.ssafy.com}"
PROJECT="${GITLAB_PROJECT:-s15-bigdata-recom-sub1/S15P21C104}"
SECRETS="${ONLYTODAY_SECRETS:-/srv/onlytoday/secrets}"
DRY=0
[ "${1:-}" = "--dry-run" ] && DRY=1

: "${GITLAB_TOKEN:?GITLAB_TOKEN 환경변수가 필요합니다 (scope: api)}"

PID=$(printf '%s' "$PROJECT" | sed 's|/|%2F|g')
API="$HOST/api/v4/projects/$PID"
AUTH=(-H "PRIVATE-TOKEN: $GITLAB_TOKEN")

say() { printf '  %s\n' "$*"; }

# --- 사전 점검 -------------------------------------------------------------
for f in keystore.base64 keystore-password.txt; do
  [ -r "$SECRETS/$f" ] || { echo "FATAL: $SECRETS/$f 를 읽을 수 없습니다"; exit 1; }
done

CODE=$(curl -s -o /tmp/gl.$$ -w '%{http_code}' "${AUTH[@]}" "$API")
if [ "$CODE" != "200" ]; then
  if [ "$DRY" = 1 ]; then
    say "WARN: 프로젝트 접근 실패 (HTTP $CODE) — dry-run 이므로 로컬 부분만 보여줍니다"
    rm -f /tmp/gl.$$
  else
    echo "FATAL: 프로젝트 접근 실패 (HTTP $CODE). 토큰 scope 가 api 인지 확인하세요."
    head -c 300 /tmp/gl.$$; echo; rm -f /tmp/gl.$$; exit 1
  fi
fi
if [ -s /tmp/gl.$$ ]; then
  say "프로젝트: $(python3 -c 'import json,sys;print(json.load(open("/tmp/gl.'$$'")).get("path_with_namespace","?"))' 2>/dev/null || echo "$PROJECT")"
  rm -f /tmp/gl.$$
fi

KS_B64=$(cat "$SECRETS/keystore.base64")
KS_PW=$(cat "$SECRETS/keystore-password.txt")

# --- 1. CI 변수 ------------------------------------------------------------
# put_var <키> <값> <타입 env_var|file> <마스킹 true|false>
put_var() {
  local key="$1" val="$2" type="$3" mask="$4"
  if [ "$DRY" = 1 ]; then
    say "[dry-run] $key  type=$type protected=true masked=$mask  (${#val} bytes)"
    return
  fi
  # 이미 있으면 PUT, 없으면 POST. 있는 걸 POST 하면 400 이 난다.
  local exists
  exists=$(curl -s -o /dev/null -w '%{http_code}' "${AUTH[@]}" "$API/variables/$key")
  local method=POST target="$API/variables"
  if [ "$exists" = "200" ]; then method=PUT; target="$API/variables/$key"; fi
  local out code
  out=$(curl -s -w '\n%{http_code}' -X "$method" "${AUTH[@]}" "$target" \
        --form-string "key=$key" \
        --form-string "value=$val" \
        --form-string "variable_type=$type" \
        --form-string "protected=true" \
        --form-string "masked=$mask" \
        --form-string "environment_scope=*")
  code=$(printf '%s' "$out" | tail -1)
  if [ "$code" = "200" ] || [ "$code" = "201" ]; then
    say "$key  ${method}  OK  (type=$type, masked=$mask)"
  else
    say "$key  ${method}  실패 HTTP $code"
    printf '%s' "$out" | head -c 300 | sed 's/^/      /'
    return 1
  fi
}

echo "[1/2] CI 변수"
put_var ANDROID_KEYSTORE_BASE64   "$KS_B64"   file    false
put_var ANDROID_KEYSTORE_PASSWORD "$KS_PW"    env_var true
put_var ANDROID_KEY_ALIAS         "oneulman"  env_var false
put_var ANDROID_KEY_PASSWORD      "$KS_PW"    env_var true

# --- 2. dev 브랜치 보호 ----------------------------------------------------
# 30 = Developer. Maintainer(40) 로 두면 팀원이 dev 에 푸시하지 못한다.
echo
echo "[2/2] dev 브랜치 보호"
protect() {
  local br="$1"
  local cur
  cur=$(curl -s -o /dev/null -w '%{http_code}' "${AUTH[@]}" "$API/protected_branches/$br")
  if [ "$DRY" = 1 ]; then
    say "[dry-run] $br  현재 $( [ "$cur" = 200 ] && echo '보호됨' || echo '비보호' ) → 보호 + Developer 푸시/머지 허용"
    return
  fi
  # 이미 보호돼 있으면 설정이 다를 수 있으므로 지우고 다시 만든다.
  [ "$cur" = "200" ] && curl -s -o /dev/null -X DELETE "${AUTH[@]}" "$API/protected_branches/$br"
  local out code
  out=$(curl -s -w '\n%{http_code}' -X POST "${AUTH[@]}" "$API/protected_branches" \
        --form-string "name=$br" \
        --form-string "push_access_level=30" \
        --form-string "merge_access_level=30" \
        --form-string "allow_force_push=false")
  code=$(printf '%s' "$out" | tail -1)
  if [ "$code" = "201" ]; then
    say "$br  보호됨 (push/merge: Developer 이상, force push 금지)"
  else
    say "$br  실패 HTTP $code"
    printf '%s' "$out" | head -c 300 | sed 's/^/      /'
    return 1
  fi
}
protect dev

# --- 확인 ------------------------------------------------------------------
if [ "$DRY" = 0 ]; then
  echo
  echo "등록된 변수:"
  curl -s "${AUTH[@]}" "$API/variables" > /tmp/glv.$$
  python3 - /tmp/glv.$$ <<'PYV'
import json, sys
rows = json.load(open(sys.argv[1]))
want = ("ANDROID_", "KAKAO_", "GOOGLE_")
for v in sorted(rows, key=lambda r: r["key"]):
    if v["key"].startswith(want):
        print("  {:<26} type={:<8} protected={} masked={}".format(
            v["key"], v["variable_type"], v["protected"], v["masked"]))
PYV
  rm -f /tmp/glv.$$
  echo
  echo "보호 브랜치:"
  curl -s "${AUTH[@]}" "$API/protected_branches" > /tmp/glb.$$
  python3 - /tmp/glb.$$ <<'PYB'
import json, sys
for b in json.load(open(sys.argv[1])):
    pu = ",".join(a["access_level_description"] for a in b.get("push_access_levels", []))
    me = ",".join(a["access_level_description"] for a in b.get("merge_access_levels", []))
    print("  {:<12} push={:<24} merge={:<24} force_push={}".format(
        b["name"], pu, me, b.get("allow_force_push")))
PYB
  rm -f /tmp/glb.$$
  echo
  echo "다음 dev 빌드부터 릴리스 키로 서명됩니다."
  echo "확인할 로그:  APK 서명 SHA-1  b68145e6575ed288986372b02a182598a4cdb687"
fi
