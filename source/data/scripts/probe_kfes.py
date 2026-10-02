"""kfes 상세 페이지 존재 여부를 실제로 확인해 payload.kfes_ok 를 채운다.

왜 필요한가
  tourapi 의 source_url 을 kfes 템플릿으로 바꾸면 약 35% 가 500/404 가 된다.
  '대한민국 구석구석' 에 축제 상세 페이지가 없는 행사가 섞여 있기 때문이다.
  fix_tourapi_fallback.py 는 payload.kfes_ok 가 False 인 것만 네이버 검색으로
  돌리는데, 이 값은 새 수집기가 넣는다. 즉 이미 DB 에 있는 행은 재수집될
  때까지 비어 있어 폴백이 한 건도 걸리지 않는다. 이 스크립트가 그 간극을 메운다.

무엇을 하는가
  진행중·예정(end_date >= 오늘) 인 tourapi 행사의 kfes URL 을 실제로 열어보고
    페이지 있음 → kfes_ok=True,  source_url 은 kfes 그대로
    페이지 없음 → kfes_ok=False, source_url 을 네이버 검색으로 교체
  종료된 행사는 건드리지 않는다 (앱에 안 나오는데 요청만 늘린다).

  '서비스 지연 안내' 는 스로틀링이지 결측이 아니다. 잠깐 쉬고 다시 시도한다.
  끝까지 판정이 안 되면 건드리지 않는다 — 멀쩡한 링크를 네이버로 떨어뜨리는
  것보다 그대로 두는 편이 낫다.

  python -m scripts.probe_kfes --dry-run
  python -m scripts.probe_kfes
"""
import sys, os, json, time, argparse, re
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import quote
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, datetime, requests, config

UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/120.0 Safari/537.36")
KFES = "https://korean.visitkorea.or.kr/kfes/detail/fstvlDetail.do?cmsCntntsId={}"
THROTTLE = "서비스 지연 안내"
TITLE = re.compile(r"<title>([^<]*)</title>")


def probe(cid: str, tries: int = 4):
    """(있음?, 사유). 판정 불가면 (None, 사유)."""
    for i in range(tries):
        try:
            r = requests.get(KFES.format(cid), headers={"User-Agent": UA}, timeout=20)
        except requests.RequestException as e:
            time.sleep(1.5 * (i + 1))
            last = type(e).__name__
            continue
        if r.status_code in (404, 500):
            return False, f"HTTP {r.status_code}"
        m = TITLE.search(r.text)
        title = m.group(1) if m else ""
        if THROTTLE in title:
            time.sleep(2.0 * (i + 1))      # 스로틀 — 쉬었다 재시도
            last = "스로틀"
            continue
        if "구석구석 축제" in title:
            return True, title[:40]
        return False, title[:40] or f"HTTP {r.status_code}"
    return None, last


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--workers", type=int, default=6)
    args = ap.parse_args()

    conn = sqlite3.connect(config.DB_PATH)
    today = config.today_kst().isoformat()
    rows = conn.execute(
        "SELECT event_id, title, payload FROM events "
        "WHERE source='tourapi' AND end_date >= ?", (today,)).fetchall()
    print(f"대상 {len(rows)}건 (진행중·예정 tourapi)")

    def work(row):
        eid, title, p = row
        cid = eid.split(":", 1)[1]
        ok, why = probe(cid)
        return eid, title, p, ok, why

    results = list(ThreadPoolExecutor(args.workers).map(work, rows))

    found = missing = unknown = 0
    updates = []
    for eid, title, p, ok, why in results:
        if ok is None:
            unknown += 1
            print(f"  ? 판정불가 {title[:24]:<26} {why}")
            continue
        d = json.loads(p)
        d["kfes_ok"] = ok
        if ok:
            found += 1
        else:
            missing += 1
            d["source_url"] = ("https://search.naver.com/search.naver?query="
                               + quote(title))
        updates.append((json.dumps(d, ensure_ascii=False), eid))

    print(f"\n  kfes 있음 {found} / 없음 {missing} / 판정불가 {unknown}")
    if args.dry_run:
        print("  --dry-run 이므로 쓰지 않았습니다.")
    else:
        conn.executemany("UPDATE events SET payload=? WHERE event_id=?", updates)
        conn.commit()
        print(f"  {len(updates)}건 반영 완료")
    conn.close()


if __name__ == "__main__":
    main()
