"""
카카오 로컬 API 지오코딩: 주소/장소명 → 좌표.

2단 캐시 구조:
  1차: 메모리(lru_cache) — 같은 실행 내 중복 차단
  2차: DB(geocode_cache) — 실행 간 영구 보존 (실패 결과도 캐시)
캐시 미스 시에만 카카오 호출 → 결과를 DB에 기록.
"""
import sqlite3
from datetime import datetime
from functools import lru_cache
from typing import Optional

import requests

import config
from schemas.event import GeoPoint

KAKAO_ADDRESS_URL = "https://dapi.kakao.com/v2/local/search/address.json"
KAKAO_KEYWORD_URL = "https://dapi.kakao.com/v2/local/search/keyword.json"

# 통계 (배치 끝에 출력용)
stats = {"db_hit": 0, "api_call": 0}


def _cache_conn() -> sqlite3.Connection:
    # geocoder 전용의 가벼운 연결 (main의 커넥션과 독립)
    import os
    os.makedirs(os.path.dirname(config.DB_PATH), exist_ok=True)
    conn = sqlite3.connect(config.DB_PATH)
    conn.execute("""CREATE TABLE IF NOT EXISTS geocode_cache (
        query TEXT PRIMARY KEY, lat REAL, lng REAL,
        hit_count INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL)""")
    return conn


@lru_cache(maxsize=10_000)
def geocode(query: str) -> Optional[GeoPoint]:
    """주소/장소명 → GeoPoint. 실패 시 None (실패도 캐시됨)."""
    if not query or not query.strip():
        return None
    q = query.strip()

    conn = _cache_conn()
    try:
        # ── 2차 캐시(DB) 조회 ──
        row = conn.execute(
            "SELECT lat, lng FROM geocode_cache WHERE query = ?", (q,)
        ).fetchone()
        if row is not None:
            stats["db_hit"] += 1
            conn.execute(
                "UPDATE geocode_cache SET hit_count = hit_count + 1 WHERE query = ?", (q,)
            )
            conn.commit()
            lat, lng = row
            return GeoPoint(lat=lat, lng=lng) if lat is not None else None

        # ── 캐시 미스 → 카카오 호출 ──
        stats["api_call"] += 1
        point = _call_kakao(q)

        # 결과 저장 (실패면 lat/lng NULL)
        conn.execute(
            "INSERT OR REPLACE INTO geocode_cache (query, lat, lng, created_at) "
            "VALUES (?, ?, ?, ?)",
            (q, point.lat if point else None, point.lng if point else None,
             datetime.now().isoformat()),
        )
        conn.commit()
        return point
    finally:
        conn.close()


def _call_kakao(query: str) -> Optional[GeoPoint]:
    headers = {"Authorization": f"KakaoAK {config.KAKAO_REST_API_KEY}"}
    resp = requests.get(KAKAO_ADDRESS_URL, headers=headers,
                        params={"query": query}, timeout=10)
    resp.raise_for_status()
    docs = resp.json().get("documents", [])

    if not docs:  # 주소 검색 실패 → 키워드 검색 폴백
        resp = requests.get(KAKAO_KEYWORD_URL, headers=headers,
                            params={"query": query}, timeout=10)
        resp.raise_for_status()
        docs = resp.json().get("documents", [])
        if not docs:
            return None

    first = docs[0]
    # 카카오는 x=경도, y=위도!
    return GeoPoint(lat=float(first["y"]), lng=float(first["x"]))


def print_stats() -> None:
    total = stats["db_hit"] + stats["api_call"]
    if total:

        print(f"  [지오코딩] 총 {total}회 요청 - DB 캐시 적중 {stats['db_hit']}회 "
              f"({stats['db_hit']/total:.0%}), 카카오 호출 {stats['api_call']}회")

if __name__ == "__main__":
    result = geocode("서울특별시 중구 세종대로 110")
    print(f"서울시청: {result}")
    print_stats()