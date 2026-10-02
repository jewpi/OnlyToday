"""
이미 저장된 예매처 링크의 스킴을 정리한다.

수집기(collectors/kopis.py)는 이제 저장할 때 정규화하지만, 그 전에 들어온
행은 http 이거나 스킴이 아예 없다. 안드로이드가 평문 HTTP 를 막으므로 앱에서
열리지 않는다. 이 스크립트가 기존 행을 한 번 훑어 같은 규칙으로 맞춘다.

판단 로직은 enrichers/link_scheme.normalize 를 그대로 쓴다. 여기서 따로
구현하면 수집기와 결과가 갈라진다.

    python scripts/fix_booking_https.py --dry-run   # 무엇이 바뀌는지만 본다
    python scripts/fix_booking_https.py             # 실제 반영
"""
import argparse
import json
import sqlite3
import sys
from collections import Counter
from pathlib import Path
from urllib.parse import urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import config                                   # noqa: E402
from enrichers import link_scheme               # noqa: E402


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true", help="바꾸지 않고 결과만 출력")
    args = ap.parse_args()

    conn = sqlite3.connect(config.DB_PATH)
    conn.row_factory = sqlite3.Row
    rows = conn.execute(
        "SELECT event_id, payload FROM events WHERE payload LIKE '%relates%'"
    ).fetchall()
    print(f"검사 대상 {len(rows)}건")

    changed_rows = 0
    per_host = Counter()
    kept = Counter()
    updates = []

    for row in rows:
        payload = json.loads(row["payload"] or "{}")
        relates = (payload.get("raw_data") or {}).get("relates") or []
        touched = False
        for rel in relates:
            before = (rel.get("url") or "").strip()
            if not before:
                continue
            after = link_scheme.normalize(before)
            if after and after != before:
                host = urlsplit(after).netloc
                per_host[host] += 1
                rel["url"] = after
                touched = True
            elif before.startswith("http://"):
                kept[urlsplit(before).netloc] += 1
        if touched:
            changed_rows += 1
            updates.append((json.dumps(payload, ensure_ascii=False), row["event_id"]))

    print(f"\n=== 바뀌는 링크 {sum(per_host.values())}개 / 행 {changed_rows}건 ===")
    for host, n in per_host.most_common():
        print(f"  {host:<30} {n:>5}개")
    if kept:
        print(f"\n=== https 미지원이라 http 로 두는 링크 {sum(kept.values())}개 ===")
        for host, n in kept.most_common(10):
            print(f"  {host:<30} {n:>5}개")

    if args.dry_run:
        print("\n--dry-run 이라 저장하지 않았습니다.")
        conn.close()
        return

    conn.executemany("UPDATE events SET payload = ? WHERE event_id = ?", updates)
    conn.commit()
    print(f"\n{len(updates)}건 반영 완료")
    conn.close()


if __name__ == "__main__":
    main()
    link_scheme.print_stats()
