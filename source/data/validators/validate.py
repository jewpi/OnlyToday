"""
검증/격리 레이어.

흐름:
  수집기 → (pydantic 검증 실패 = Tier 1 결측) → 지오코딩 등 Derive 시도
        → 그래도 실패 → QuarantinedEvent 로 격리 (버리지 않음)

격리 데이터는 소스별 결측률 통계의 원천이 된다.
"""
from datetime import datetime, date

from schemas.event import Event, QuarantinedEvent


def validate_business_rules(event: Event) -> list[str]:
    """스키마 통과 후의 비즈니스 규칙 검증. 경고 목록 반환 (비면 통과)."""
    warnings: list[str] = []

    if event.end_date < date.today():
        warnings.append(f"이미 종료된 행사 (end_date={event.end_date})")

    if event.start_date and event.start_date > event.end_date:
        warnings.append("시작일이 종료일보다 늦음")

    if event.description and len(event.description) < 10:
        warnings.append("description이 너무 짧아 임베딩 품질 저하 우려")

    return warnings


def quarantine(source: str, raw: dict, missing: list[str], reason: str) -> QuarantinedEvent:
    return QuarantinedEvent(
        source=source,
        raw_data=raw,
        missing_fields=missing,
        quarantined_at=datetime.now(),
        reason=reason,
    )
