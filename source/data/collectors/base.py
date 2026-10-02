"""
수집기 공통 인터페이스.

새 소스를 붙일 때마다 이 클래스를 상속해서 fetch_raw()와 to_event()만 구현하면
파이프라인의 나머지(검증, 저장, 지오코딩)는 그대로 재사용된다.
"""
from abc import ABC, abstractmethod
from datetime import datetime

from schemas.event import Event


class BaseCollector(ABC):
    source_name: str = "unknown"

    @abstractmethod
    def fetch_raw(self) -> list[dict]:
        """소스 API/페이지에서 원본 데이터 목록을 가져온다."""
        ...

    @abstractmethod
    def to_event(self, raw: dict) -> Event:
        """원본 1건을 통합 Event 스키마로 변환한다.
        Tier 1 필드가 결측이면 pydantic ValidationError가 발생하고,
        호출부(파이프라인)에서 잡아 격리 처리한다."""
        ...

    def collect(self) -> tuple[list[Event], list[dict]]:
        """수집 실행. (성공 이벤트 목록, 실패 원본 목록) 반환."""
        events: list[Event] = []
        failed: list[dict] = []
        for raw in self.fetch_raw():
            try:
                events.append(self.to_event(raw))
            except Exception as e:
                failed.append({"raw": raw, "error": str(e), "at": datetime.now().isoformat()})
        return events, failed
