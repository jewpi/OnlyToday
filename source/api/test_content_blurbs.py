"""콘텐츠 한 줄 소개: 생성문 검증, 사실 카드 구성, 추천 이유 결합."""
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import blurb_generator
import blurb_worker
import content_blurbs
from schemas import RecommendationOut, SectionsOut

FACTS = {
    "title": "서강은 피아노 독주회",
    "genre": "서양음악(클래식)",
    "venue": "예술의전당 리사이틀홀",
    "cast": "서강은",
    "runtime": "1시간 20분",
    "age": "만 7세 이상",
    "price": "전석 30,000원",
}


class BlurbValidationTests(unittest.TestCase):
    def test_accepts_grounded_one_liner(self):
        self.assertIsNone(
            blurb_generator.validate("서강은이 연주하는 1시간 20분 피아노 리사이틀", FACTS)
        )

    def test_rejects_numbers_missing_from_facts(self):
        rejected = blurb_generator.validate("3회 앙코르가 준비된 피아노 독주회", FACTS)
        self.assertIn("숫자", rejected or "")

    def test_accepts_numbers_with_different_comma_style(self):
        self.assertIsNone(blurb_generator.validate("전석 30000원 클래식 독주회", FACTS))

    def test_rejects_promotional_words_and_title_copy(self):
        self.assertIn("금지어", blurb_generator.validate("감동적인 피아노 독주회", FACTS))
        self.assertEqual("제목 반복", blurb_generator.validate("서강은 피아노 독주회", FACTS))

    def test_rejects_too_long(self):
        self.assertIn("길이", blurb_generator.validate("가" * 40, FACTS))

    def test_clean_keeps_first_line_without_quotes_or_period(self):
        raw = '\n"서강은의 1시간 20분 피아노 리사이틀."\n\n부가 설명'
        self.assertEqual(blurb_generator.clean(raw), "서강은의 1시간 20분 피아노 리사이틀")

    def test_clean_strips_list_marker_but_keeps_leading_number_in_text(self):
        self.assertEqual(blurb_generator.clean("1. 가족 인형극"), "가족 인형극")
        self.assertEqual(blurb_generator.clean("- 가족 인형극"), "가족 인형극")
        self.assertEqual(blurb_generator.clean("36개월 이상 관람 인형극"), "36개월 이상 관람 인형극")

    def test_prompt_lists_only_filled_facts_and_bans_invention(self):
        prompt = blurb_generator.prompt_for({"title": "A", "genre": None, "price": ""})
        self.assertIn("제목: A", prompt)
        self.assertNotIn("장르:", prompt)
        self.assertIn("사실 카드에 없는 내용은 절대", prompt)


class FactCardTests(unittest.TestCase):
    def _row(self, **overrides):
        base = {
            "event_id": "kopis:PF1", "title": "미운오리새끼 [순천]", "category": "공연",
            "source": "kopis", "start_date": "2026-09-18", "end_date": "2026-09-18",
        }
        base.update(overrides)
        return base

    def test_strips_escaped_html_from_description(self):
        text = blurb_worker.strip_html("&lt;p class=&quot;0&quot;&gt;기증 &lt;b&gt;복식&lt;/b&gt; 인물화&lt;/p&gt;")
        self.assertEqual(text, "기증 복식 인물화")

    def test_kopis_payload_keeps_detail_fields_and_marks_id(self):
        payload = {
            "tags": ["연극"], "location_name": "순천문화예술회관",
            "raw_data": {"mt20id": "PF1", "genrenm": "연극", "prfruntime": "1시간",
                         "prfage": "36개월 이상", "pcseguidance": "전석 6,000원", "sty": "<p>오리</p>"},
        }
        facts = blurb_worker.facts_from_payload(self._row(), payload)
        self.assertEqual(facts["genre"], "연극")
        self.assertEqual(facts["runtime"], "1시간")
        self.assertEqual(facts["price"], "전석 6,000원")
        self.assertEqual(facts["period"], "2026-09-18 하루")
        self.assertEqual(facts["description"], "오리")
        self.assertEqual(facts["_mt20id"], "PF1")

    def test_enrich_skips_kopis_lookup_when_details_present(self):
        candidate = blurb_worker.Candidate("kopis:PF1", "t", {"_mt20id": "PF1", "cast": "a"})
        with patch("blurb_worker.kopis_details") as lookup:
            blurb_worker.enrich(candidate)
        lookup.assert_not_called()
        self.assertNotIn("_mt20id", candidate.facts)

    def test_enrich_merges_kopis_details_without_overwriting(self):
        candidate = blurb_worker.Candidate("kopis:PF1", "t", {"_mt20id": "PF1", "genre": "연극"})
        with patch("blurb_worker.kopis_details", return_value={"genre": "뮤지컬", "cast": "홍길동"}), \
                patch("blurb_worker.time.sleep"):
            blurb_worker.enrich(candidate)
        self.assertEqual(candidate.facts["genre"], "연극")
        self.assertEqual(candidate.facts["cast"], "홍길동")


class ApplyToSectionsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.patcher = patch.object(
            content_blurbs.config, "INTERACTION_DB_PATH", str(Path(self.temp.name) / "s.db")
        )
        self.patcher.start()
        self.addCleanup(self.patcher.stop)

    def _item(self, event_id, title, **overrides):
        base = dict(
            id=event_id, title=title, category="performance", place="서울",
            section="onlyToday", reason="공연을 좋아하고 오늘 하루만 열려요",
            today_score=70, distance_km=1.0,
        )
        base.update(overrides)
        return RecommendationOut(**base)

    def _apply(self, item):
        sections = SectionsOut(only_today=[item], from_today=[], maybe_today=[])
        content_blurbs.apply_to_sections(sections)
        return item.reason

    def test_similar_history_becomes_a_modifier_sentence(self):
        content_blurbs.save("e1", "독주회", "서강은의 1시간 20분 피아노 리사이틀", FACTS, "m")
        item = self._item(
            "e1", "독주회", reason_basis="최근 본 '오렌지'와 비슷해요", reason_basis_kind="similar",
        )
        self.assertEqual(
            self._apply(item), "최근 본 '오렌지'와 비슷한 서강은의 1시간 20분 피아노 리사이틀"
        )

    def test_revisit_frequent_and_nearby_read_as_sentences(self):
        content_blurbs.save("e1", "독주회", "서강은의 피아노 리사이틀", FACTS, "m")
        revisit = self._item(
            "e1", "독주회", reason_basis="최근 관심 있게 본 공연이에요", reason_basis_kind="revisit",
        )
        self.assertEqual(self._apply(revisit), "최근 관심 있게 본 서강은의 피아노 리사이틀")
        frequent = self._item(
            "e1", "독주회", category="exhibition",
            reason_basis="최근 전시를 자주 보셨어요", reason_basis_kind="frequent",
        )
        self.assertEqual(self._apply(frequent), "서강은의 피아노 리사이틀, 요즘 자주 보시는 전시예요")
        nearby = self._item(
            "e1", "독주회", distance_km=0.9,
            reason_basis="지금 위치에서 900m", reason_basis_kind="nearby",
        )
        self.assertEqual(self._apply(nearby), "서강은의 피아노 리사이틀, 여기서 900m")

    def test_interest_match_or_guest_gets_blurb_only(self):
        content_blurbs.save("e1", "독주회", "클래식 독주회", FACTS, "m")
        guest = self._item("e1", "독주회", reason="오늘 하루만 열려요")
        self.assertEqual(self._apply(guest), "클래식 독주회")
        liked = self._item("e1", "독주회", explicit_interest_match=True)
        self.assertEqual(self._apply(liked), "클래식 독주회")

    def test_weather_and_astro_and_missing_blurbs_keep_reason(self):
        content_blurbs.save("w1", "야외 축제", "강변 야외 축제", FACTS, "m")
        weather = self._item("w1", "야외 축제", weather_last_chance=True, reason="비 오기 전 마지막 날")
        astro = self._item("astro:2026-09-18:1", "유성우", reason="오늘 밤 관측")
        plain = self._item("e9", "없는 소개", reason="오늘 하루만 열려요")
        sections = SectionsOut(only_today=[weather, astro, plain], from_today=[], maybe_today=[])
        content_blurbs.apply_to_sections(sections)
        self.assertEqual(weather.reason, "비 오기 전 마지막 날")
        self.assertEqual(astro.reason, "오늘 밤 관측")
        self.assertEqual(plain.reason, "오늘 하루만 열려요")

    def test_stale_blurb_is_ignored_when_title_changed(self):
        content_blurbs.save("e1", "옛 제목", "옛 소개", FACTS, "m")
        item = self._item("e1", "새 제목")
        self.assertEqual(self._apply(item), "공연을 좋아하고 오늘 하루만 열려요")
        self.assertFalse(content_blurbs.cached("e1", "새 제목"))
        self.assertTrue(content_blurbs.cached("e1", "옛 제목"))

    def test_reserve_attempt_enforces_daily_cap(self):
        with patch.object(content_blurbs.config, "BLURB_MAX_PER_DAY", 1):
            self.assertTrue(content_blurbs.reserve_attempt("a", "t"))
            self.assertFalse(content_blurbs.reserve_attempt("b", "t"))
        self.assertFalse(content_blurbs.reserve_attempt("a", "t"))  # 24시간 재시도 간격


if __name__ == "__main__":
    unittest.main()
