#!/usr/bin/env python3
"""
APK 업데이트 매니페스트(latest.json)를 표준출력으로 낸다.

왜 필요한가
  안드로이드는 플레이 스토어를 거치지 않은 앱을 스스로 업데이트할 수 없다.
  그래서 앱이 시작할 때 이 파일을 읽어 자기 versionCode 와 비교하고, 더 크면
  다운로드 링크를 안내한다. nginx 가 /apk/ 를 이미 서비스하므로 서버 코드는
  필요 없고 파일만 놓으면 된다.

왜 별도 스크립트인가
  .gitlab-ci.yml 의 블록 스칼라 안에 파이썬을 인라인으로 넣을 수 없다.
  YAML 블록은 내용을 들여써야 하는데 파이썬 최상위 문장은 들여쓸 수 없다.

입력 (환경변수)
  CI_PIPELINE_IID      versionCode 로 쓴다 (파이프라인마다 증가)
  VERSION_NAME         apkanalyzer 로 뽑은 android:versionName
  APK_BYTES            APK 크기 (앱에서 다운로드 용량 표시용)
  SIGNING_SHA256       APK 서명 인증서 SHA-256
  CI_COMMIT_SHORT_SHA  커밋
  CI_COMMIT_BRANCH     브랜치 (선택)
  CI_COMMIT_TITLE      커밋 제목 → 릴리스 노트로 노출 (선택)
  APK_DOWNLOAD_URL     다운로드 주소 (선택, 기본값은 운영 주소)

실행
  APK_BYTES=$(stat -c%s app.apk) VERSION_NAME=1.0.0 \
    python3 infra/scripts/write-apk-manifest.py > latest.json
"""
import json
import os
import sys
from datetime import datetime, timedelta, timezone

KST = timezone(timedelta(hours=9))
DEFAULT_URL = "https://oneulman.duckdns.org/apk/oneulman-latest.apk"


def build() -> dict:
    missing = [k for k in ("CI_PIPELINE_IID", "VERSION_NAME", "APK_BYTES",
                           "SIGNING_SHA256")
               if not os.environ.get(k)]
    if missing:
        sys.exit(f"FATAL: 환경변수가 없습니다: {', '.join(missing)}")

    return {
        "versionCode": int(os.environ["CI_PIPELINE_IID"]),
        "versionName": os.environ["VERSION_NAME"],
        "commit": os.environ.get("CI_COMMIT_SHORT_SHA", ""),
        "branch": os.environ.get("CI_COMMIT_BRANCH", ""),
        "notes": os.environ.get("CI_COMMIT_TITLE", ""),
        "builtAt": datetime.now(KST).isoformat(timespec="seconds"),
        "apkBytes": int(os.environ["APK_BYTES"]),
        "signingSha256": os.environ["SIGNING_SHA256"],
        "downloadUrl": os.environ.get("APK_DOWNLOAD_URL", DEFAULT_URL),
    }


if __name__ == "__main__":
    # ensure_ascii=False: 커밋 제목이 한글이면 앱에서 그대로 보여야 한다.
    print(json.dumps(build(), ensure_ascii=False, indent=2))
