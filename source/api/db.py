"""SQLite 연결. 파이프라인이 만든 DB를 읽기 전용으로 쓴다."""
import sqlite3
from collections.abc import Iterator

import config


def open_conn() -> sqlite3.Connection:
    # uri=True + mode=ro : API 가 실수로 파이프라인 데이터를 쓰는 것을 막는다.
    #
    # check_same_thread=False 인 이유:
    # FastAPI 는 동기 의존성(get_conn)과 동기 엔드포인트를 각각 스레드풀에
    # 던지는데, 둘이 같은 스레드라는 보장이 없다. 다르게 걸리면 sqlite3 가
    # ProgrammingError 를 내고 500 이 된다. 동시 요청이 있을 때만 재현돼
    # 드문드문 터졌다.
    # 연결은 요청마다 새로 열고(get_conn) 한 요청 안에서는 순차적으로만
    # 쓰이므로, 이 검사를 꺼도 한 연결을 두 스레드가 동시에 건드릴 일은 없다.
    conn = sqlite3.connect(
        f"file:{config.DB_PATH}?mode=ro", uri=True, check_same_thread=False
    )
    conn.row_factory = sqlite3.Row
    return conn


def get_conn() -> Iterator[sqlite3.Connection]:
    """FastAPI 의존성. 요청마다 열고 닫는다 (SQLite 는 스레드 간 공유 불가)."""
    conn = open_conn()
    try:
        yield conn
    finally:
        conn.close()


def table_exists(conn: sqlite3.Connection, name: str) -> bool:
    row = conn.execute(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (name,)
    ).fetchone()
    return row is not None
