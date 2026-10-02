"""소스 간 중복 판별 — TourAPI 축제 vs KOPIS 공연.
판정: 날짜 겹침 + 좌표 1km 이내 + 제목 공통 토큰 2개 이상
처리: 삭제하지 않고 kopis 쪽 payload에 그룹·관계만 마킹 → 노출 정책은 서빙 계층 판단
  dedup_group_id  = 대표(tourapi) event_id
  dedup_relation  = "exact"(기간 동일) | "partial"(축제 안의 일부 공연)
"""
import sys, os, re, math, json
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import sqlite3, config


def _tokens(t):
    t = re.sub(r"[\[\(].*?[\]\)]", " ", t)
    t = re.sub(r"제?\d+회|\d{4}|20\d\d", " ", t)
    return {w for w in re.split(r"[\s·,:/\-]+", t) if len(w) >= 2}


def _km(a, b):
    la1, lo1, la2, lo2 = map(math.radians, [a[0], a[1], b[0], b[1]])
    d = math.sin((la2-la1)/2)**2 + math.cos(la1)*math.cos(la2)*math.sin((lo2-lo1)/2)**2
    return 6371 * 2 * math.asin(math.sqrt(d))


def mark_duplicates(conn: sqlite3.Connection, verbose: bool = False) -> int:
    """중복 후보를 찾아 kopis 쪽에 그룹·관계 마킹. 마킹 건수 반환."""
    today = config.today_kst().isoformat()
    q = "SELECT event_id, title, start_date, end_date, lat, lng, payload FROM events WHERE source=? AND end_date >= ?"
    fest = conn.execute(q, ("tourapi", today)).fetchall()
    perf = conn.execute(q, ("kopis", today)).fetchall()

    marked = 0
    for fid, ft, fs, fe, fla, flo, _ in fest:
        ftok = _tokens(ft)
        for pid, pt, ps, pe, pla, plo, pp in perf:
            if pe < fs or ps > fe or _km((fla, flo), (pla, plo)) > 1.0:
                continue
            if len(ftok & _tokens(pt)) < 2:
                continue
            relation = "exact" if (fs == ps and fe == pe) else "partial"
            d = json.loads(pp)
            if d.get("dedup_group_id") == fid and d.get("dedup_relation") == relation:
                continue                                   # 이미 마킹됨
            d["dedup_group_id"] = fid
            d["dedup_relation"] = relation
            conn.execute("UPDATE events SET payload=? WHERE event_id=?", (json.dumps(d, ensure_ascii=False), pid))
            marked += 1
            if verbose:
                print(f"  [{relation}] {pt[:30]} → {ft[:30]}")
    conn.commit()
    return marked


if __name__ == "__main__":
    conn = sqlite3.connect(config.DB_PATH)
    n = mark_duplicates(conn, verbose=True)
    print(f"\n마킹 {n}건")
    conn.close()