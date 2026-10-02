"""
weather_verdict 배치 — '혹시 오늘?' 판정을 미리 계산해 테이블에 적재한다.

왜 배치로 빼는가
  서빙 API 가 요청마다 judge_last_chance() 를 부르면 야외 행사 1건당 최대
  5일치 예보 조회가 돌아간다. 행사 50건이면 요청 한 번에 외부 API 250회다.
  게다가 판정 결과는 하루 동안 바뀌지 않는다. 하루 한 번 계산해 넣어두면
  서빙은 JOIN 한 번으로 끝나고, 외부 API 장애가 앱 화면에 전파되지 않는다.

호출량
  OpenWeather provider 는 좌표를 0.1도(약 11km)로 반올림해 lru_cache 하고,
  한 번 호출에 5일치를 받는다. 따라서 실제 호출 수 = 대상 행사의 격자 개수다.
  (2026-09 기준 대상 15건 → 격자 12개 → 호출 12회)

실행
  cd data && python -m enrichers.weather.verdict
"""
import json
import sqlite3
import sys
from datetime import date, datetime, timedelta

import config
from enrichers.weather.base import WeatherProvider
from enrichers.weather.judge import (
    is_outdoor,
    judge_last_chance,
    judge_today_adverse,
)
from storage import db

# 며칠 지난 판정을 남겨둘지. 판정은 base_date 기준이라 지난 건 쓰이지 않지만,
# 며칠은 남겨둬야 "어제 왜 이 카드가 떴나" 를 확인할 수 있다.
KEEP_DAYS = 7


def _console(message: str) -> None:
    """Windows CP949 같은 제한된 콘솔에서도 배치 로그 때문에 중단되지 않는다."""
    encoding = sys.stdout.encoding or "utf-8"
    safe = message.encode(encoding, errors="replace").decode(encoding)
    print(safe)


def _targets(conn: sqlite3.Connection, today: date, horizon_days: int) -> list[sqlite3.Row]:
    """오늘 운영 중이고 종료일이 오늘~D+horizon인 야외 행사만 조회한다.

    오늘 끝나는 행사는 마지막 기회 판정이 아닌 악천후 감점만 기록한다.
    """
    lo = today.isoformat()
    hi = (today + timedelta(days=horizon_days)).isoformat()
    rows = conn.execute(
        """SELECT event_id, title, category, start_date, end_date,
                  lat, lng, payload
             FROM events
            WHERE (
                    (end_date BETWEEN ? AND ?
                     AND (start_date IS NULL OR start_date <= ?))
                    OR (start_date = ? AND end_date >= ?)
                  )
              AND lat IS NOT NULL AND lng IS NOT NULL""",
        (
            lo, hi, today.isoformat(), today.isoformat(), today.isoformat(),
        ),
    ).fetchall()

    # 수집기가 명시한 is_outdoor를 카테고리보다 우선한다. 따라서 실내 축제는
    # 제외되고 야외 전시는 포함될 수 있다.
    targets = []
    for row in rows:
        try:
            payload = json.loads(row["payload"] or "{}")
        except (TypeError, json.JSONDecodeError):
            payload = {}
        if not isinstance(payload, dict):
            payload = {}
        if is_outdoor(row["category"], payload):
            targets.append(row)
    return targets


def build(conn: sqlite3.Connection, provider: WeatherProvider,
          today: date | None = None, horizon_days: int | None = None,
          verbose: bool = True) -> dict:
    """판정을 계산해 weather_verdict 에 적재. 통계 dict 반환."""
    today = today or config.today_kst()
    horizon_days = horizon_days or config.WEATHER_BATCH_HORIZON_DAYS

    # 이 배치는 events 를 읽어야 한다. 쓰기 전용 함수들은 영향받지 않는다.
    conn.row_factory = sqlite3.Row

    rows = _targets(conn, today, horizon_days)
    cells = {(round(r["lat"], 1), round(r["lng"], 1)) for r in rows}
    if verbose:
        _console(f"[weather_verdict] 기준일 {today} (KST) / 창 D+1~D+{horizon_days}")
        _console(f"  대상 {len(rows)}건, 예보 격자 {len(cells)}개")

    now = datetime.now(config.KST).isoformat()
    out, promoted, failed = [], 0, 0

    for r in rows:
        try:
            today_weather = provider.get_forecast(r["lat"], r["lng"], today)
            if today_weather is None:
                adverse, rain, heatwave, adverse_reason = False, False, False, None
            else:
                adverse, rain, heatwave, adverse_reason = judge_today_adverse(
                    today_weather
                )
            ok, reason = judge_last_chance(
                r["category"], r["lat"], r["lng"],
                date.fromisoformat(r["end_date"]), provider, today,
                outdoor=True,
            )
        except Exception as e:
            # 한 건의 예보 실패가 배치 전체를 죽이면 안 된다.
            # 판정을 못 한 행사는 그냥 카드로 안 나갈 뿐이다.
            failed += 1
            if verbose:
                _console(f"  [skip] {r['title'][:30]} - {type(e).__name__}: {e}")
            continue

        out.append({
            "event_id": r["event_id"],
            "base_date": today.isoformat(),
            "is_last_chance": 1 if ok else 0,
            "reason": reason,
            "is_adverse_today": 1 if adverse else 0,
            "rain_expected": 1 if rain else 0,
            "heatwave": 1 if heatwave else 0,
            "adverse_reason": adverse_reason,
            "computed_at": now,
        })
        if ok:
            promoted += 1
            if verbose:
                _console(f"  [승격] {r['title'][:34]} (~{r['end_date']}) - {reason}")

    # is_last_chance=0 도 저장한다. "왜 이 행사는 안 떴나" 를 나중에 확인하려면
    # 판정을 안 한 것과 판정 결과가 아니었던 것을 구분할 수 있어야 한다.
    db.replace_weather_verdicts(conn, today.isoformat(), out)
    removed = db.prune_weather_verdicts(
        conn, (today - timedelta(days=KEEP_DAYS)).isoformat())

    # 판정 불가가 섞였는지 반드시 드러낸다. 전부 판정 불가면 승격 0건과
    # 겉모습이 같아서, 이 경보가 없으면 API 장애를 알아챌 방법이 없다.
    unjudged = sum(1 for o in out if o["reason"] == "예보 없음 — 판정 불가")

    stats = {"targets": len(rows), "cells": len(cells), "judged": len(out),
             "promoted": promoted, "failed": failed, "pruned": removed,
             "unjudged": unjudged}
    if verbose:
        _console(f"  판정 {len(out)}건 저장 / 승격 {promoted}건 / 실패 {failed}건 "
                 f"/ 오래된 판정 {removed}건 삭제")
        if unjudged:
            pct = unjudged / len(out) * 100 if out else 0
            _console(f"  WARN: 예보를 못 받아 판정 불가 {unjudged}건 ({pct:.0f}%) "
                     f"- OPENWEATHER_API_KEY 쿼터/유효성을 확인하세요")
    return stats


def run() -> dict:
    """CLI 진입점. 파이프라인 전체를 돌리지 않고 판정만 갱신할 때 쓴다."""
    from enrichers.weather.openweather import OpenWeatherProvider

    if not config.OPENWEATHER_API_KEY:
        raise SystemExit("OPENWEATHER_API_KEY 가 비어 있습니다 (.env 확인)")

    conn = db.get_conn()
    try:
        return build(conn, OpenWeatherProvider())
    finally:
        conn.close()


if __name__ == "__main__":
    run()
