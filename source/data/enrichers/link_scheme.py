"""
외부 링크의 스킴을 안전하게 정리한다.

안드로이드는 평문 HTTP 를 막는다. 그래서 예매처 링크를 https 로 올리고 싶지만,
무조건 바꾸면 안 된다. 지역 문예회관 예매 사이트(moonhwain 계열 등)는 https 를
아예 서비스하지 않아서, 바꾸는 순간 링크가 죽는다.

그래서 호스트마다 https 가 실제로 응답하는지 한 번 확인하고 그 결과를 DB 에
캐시한다. 호스트 수는 수십 개뿐이라 첫 수집 때만 잠깐 걸리고 그 뒤로는 공짜다.
판정 기준은 '상태 코드가 200 인가' 가 아니라 'TLS 로 응답이 오는가' 다.
403·404·423 도 https 는 되는 것이므로 지원으로 본다.
"""
import sqlite3
from datetime import datetime, timedelta
from functools import lru_cache
from urllib.parse import urlsplit

import requests

import config

TIMEOUT = 6
# 지원한다고 한 번 판정되면 뒤집힐 일이 거의 없다. 반대로 '미지원' 은 서버가
# 잠시 죽었을 수도 있으므로 2 주 뒤 다시 확인한다.
NEGATIVE_TTL_DAYS = 14
HEADERS = {"User-Agent": "onlytoday-pipeline/1.0 (SSAFY student project)"}

stats = {"cache_hit": 0, "probe": 0, "upgraded": 0, "kept_http": 0, "scheme_added": 0}


def _cache_conn() -> sqlite3.Connection:
    import os
    os.makedirs(os.path.dirname(config.DB_PATH), exist_ok=True)
    conn = sqlite3.connect(config.DB_PATH)
    conn.execute("""CREATE TABLE IF NOT EXISTS https_support (
        host TEXT PRIMARY KEY, ok INTEGER NOT NULL, checked_at TEXT NOT NULL)""")
    return conn


def _probe(host: str) -> bool:
    """https://host/ 가 TLS 로 응답하면 True. 연결 자체가 안 되면 False."""
    try:
        requests.head(f"https://{host}/", timeout=TIMEOUT, headers=HEADERS,
                      allow_redirects=False)
        return True
    except requests.exceptions.RequestException:
        pass
    # HEAD 를 거부하는 서버가 있어 GET 으로 한 번 더 본다 (본문은 받지 않는다).
    try:
        r = requests.get(f"https://{host}/", timeout=TIMEOUT, headers=HEADERS,
                         allow_redirects=False, stream=True)
        r.close()
        return True
    except requests.exceptions.RequestException:
        return False


@lru_cache(maxsize=4096)
def supports_https(host: str) -> bool:
    if not host:
        return False
    conn = _cache_conn()
    try:
        row = conn.execute(
            "SELECT ok, checked_at FROM https_support WHERE host = ?", (host,)
        ).fetchone()
        if row is not None:
            ok, checked_at = bool(row[0]), row[1]
            fresh = ok or datetime.fromisoformat(checked_at) > \
                datetime.now() - timedelta(days=NEGATIVE_TTL_DAYS)
            if fresh:
                stats["cache_hit"] += 1
                return ok
        ok = _probe(host)
        stats["probe"] += 1
        conn.execute(
            "INSERT OR REPLACE INTO https_support (host, ok, checked_at) VALUES (?, ?, ?)",
            (host, int(ok), datetime.now().isoformat(timespec="seconds")),
        )
        conn.commit()
        return ok
    finally:
        conn.close()


def normalize(url: str | None) -> str | None:
    """
    · 스킴이 없으면 붙인다 ("mangoticket.co.kr/..." → 열리지 않는 주소다)
    · http 는 그 호스트가 https 를 지원할 때만 올린다
    · 지원하지 않으면 http 그대로 둔다 (앱은 외부 브라우저로 열어야 한다)
    """
    if not url:
        return None
    url = url.strip()
    if not url:
        return None

    if "://" not in url:
        host = urlsplit("//" + url).netloc
        scheme = "https" if supports_https(host) else "http"
        stats["scheme_added"] += 1
        return f"{scheme}://{url}"

    parts = urlsplit(url)
    if parts.scheme != "http":
        return url
    if supports_https(parts.netloc):
        stats["upgraded"] += 1
        return "https://" + url[len("http://"):]
    stats["kept_http"] += 1
    return url


def print_stats() -> None:
    if not any(stats.values()):
        return
    print(f"  [링크스킴] https 승격 {stats['upgraded']}건, 스킴 보정 "
          f"{stats['scheme_added']}건, http 유지 {stats['kept_http']}건 "
          f"(호스트 확인 {stats['probe']}회 / 캐시 {stats['cache_hit']}회)")
