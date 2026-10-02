'''Focused regression checks for content scores, fallback, and ranker ordering.'''
import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import content_based
import personalization
from schemas import RecommendationOut, SectionsOut


class FakeRanker:
    def predict(self, rows):
        assert 'weather_last_chance' in rows[0]
        assert 'weather_adverse' in rows[0]
        return [rows[0]['content_similarity'] * 10]


class HybridRecommendationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.conn = sqlite3.connect(':memory:')
        self.conn.row_factory = sqlite3.Row
        self.conn.execute(
            'CREATE TABLE events(event_id TEXT, title TEXT, category TEXT, source TEXT, payload TEXT)'
        )
        events = [
            ('liked', '야간 미디어아트 전시', '전시', 'test', '{}'),
            ('similar', '빛의 미디어아트 특별 전시', '전시', 'test', '{}'),
            ('different', '축구 경기', '스포츠', 'test', '{}'),
        ]
        self.conn.executemany('INSERT INTO events VALUES (?,?,?,?,?)', events)
        self.interactions = Path(self.temp.name) / 'interactions.db'
        with patch.object(content_based.config, 'INTERACTION_DB_PATH', str(self.interactions)):
            connection = content_based._connect()
            connection.close()
        self.addCleanup(self.conn.close)
        self.addCleanup(self.temp.cleanup)

    def _sections(self):
        def item(event_id, title, category):
            return RecommendationOut(
                id=event_id, title=title, category=category, place='서울',
                section='onlyToday', reason='오늘 종료', today_score=70,
                distance_km=2.0,
            )
        return SectionsOut(
            only_today=[
                item('similar', '빛의 미디어아트 특별 전시', 'exhibition'),
                item('different', '축구 경기', 'sports'),
            ],
            from_today=[], maybe_today=[],
        )

    def test_content_based_prefers_related_new_event(self):
        from interaction_store import record_interaction
        with patch.object(content_based.config, 'INTERACTION_DB_PATH', str(self.interactions)):
            record_interaction('device-demo', 'liked', 'LIKE')
            sections = self._sections()
            candidates = [(item, self.conn.execute(
                'SELECT * FROM events WHERE event_id=?', (item.id,)
            ).fetchone()) for item in sections.only_today]
            scores = content_based.content_scores('device-demo', self.conn, candidates)
        self.assertGreater(scores['similar'], scores['different'])

    def test_without_behavior_keeps_rule_scores(self):
        sections = self._sections()
        context = personalization.PersonalizationContext('device-new', 0, {}, None)
        with patch.object(content_based.config, 'INTERACTION_DB_PATH', str(self.interactions)):
            personalization.personalize_sections(context, sections, self.conn, set())
        self.assertFalse(context.content_based_applied)
        self.assertFalse(context.ranker_applied)
        self.assertTrue(all(item.today_score == 70 for item in sections.only_today))

    def test_ranker_applies_when_behavior_exists(self):
        sections = self._sections()
        context = personalization.PersonalizationContext('device-demo', 1, {}, FakeRanker())
        with patch('personalization.content_based.content_scores', return_value={
            'similar': 0.8, 'different': 0.1,
        }):
            personalization.personalize_sections(context, sections, self.conn, set())
        self.assertTrue(context.ranker_applied)
        self.assertEqual(sections.only_today[0].id, 'similar')
        self.assertIsNotNone(sections.only_today[0].ranker_score)

    def test_ranker_cannot_remove_outdoor_weather_penalty(self):
        fair = RecommendationOut(
            id='fair', title='맑은 날 야외 행사', category='festival',
            place='서울', section='onlyToday', reason='오늘 종료',
            today_score=80, distance_km=2.0,
        )
        rainy = RecommendationOut(
            id='rainy', title='비 오는 야외 행사', category='festival',
            place='서울', section='onlyToday', reason='비 예보',
            today_score=68, distance_km=2.0, weather_adverse=True,
            weather_penalty=12,
        )
        sections = SectionsOut(
            only_today=[rainy, fair], from_today=[], maybe_today=[]
        )
        context = personalization.PersonalizationContext(
            'device-demo', 1, {}, FakeRanker()
        )
        with patch('personalization.content_based.content_scores', return_value={
            'rainy': 0.5, 'fair': 0.5,
        }):
            personalization.personalize_sections(
                context, sections, self.conn, set()
            )
        self.assertEqual(sections.only_today[0].id, 'fair')
        self.assertEqual(fair.today_score - rainy.today_score, 12)

    def test_diversity_never_promotes_a_large_score_gap(self):
        def item(event_id, category, score):
            return RecommendationOut(
                id=event_id, title=event_id, category=category, place='서울',
                section='onlyToday', reason='오늘 종료', today_score=score,
            )
        items = [
            item('a-high', 'performance', 90),
            item('a-next', 'performance', 89),
            item('b-low', 'festival', 70),
        ]
        result = personalization.diversify(items)
        self.assertEqual(
            [candidate.id for candidate in result],
            ['a-high', 'a-next', 'b-low'],
        )

    def test_diversity_rotates_categories_within_score_tolerance(self):
        def item(event_id, category, score):
            return RecommendationOut(
                id=event_id, title=event_id, category=category, place='서울',
                section='onlyToday', reason='오늘 종료', today_score=score,
            )
        items = [
            item('a-high', 'performance', 90),
            item('a-next', 'performance', 89),
            item('b-close', 'festival', 88),
        ]
        result = personalization.diversify(items)
        self.assertEqual(
            [candidate.id for candidate in result],
            ['a-high', 'b-close', 'a-next'],
        )

    def test_ranker_preserves_order_when_display_scores_round_equal(self):
        class CloseRanker:
            def predict(self, rows):
                return [0.02 if rows[0]['source'] == 'higher' else 0.01]

        self.conn.executemany(
            'INSERT INTO events VALUES (?,?,?,?,?)',
            [
                ('higher', '높은 모델 점수', '전시', 'higher', '{}'),
                ('lower', '낮은 모델 점수', '전시', 'lower', '{}'),
            ],
        )
        items = [
            RecommendationOut(
                id=event_id, title=event_id, category='exhibition',
                place='서울', section='onlyToday', reason='오늘 종료',
                today_score=70, distance_km=2,
            )
            for event_id in ('lower', 'higher')
        ]
        sections = SectionsOut(
            only_today=items, from_today=[], maybe_today=[]
        )
        context = personalization.PersonalizationContext(
            'device-demo', 1, {}, CloseRanker()
        )
        with patch('personalization.content_based.content_scores', return_value={}):
            personalization.personalize_sections(
                context, sections, self.conn, set()
            )
        self.assertEqual(items[0].today_score, items[1].today_score)
        self.assertEqual(sections.only_today[0].id, 'higher')

    def test_ranker_status_reports_loaded_bundle(self):
        with patch('personalization._load_bundle', return_value={
            'model': FakeRanker(),
            'model_version': 'test-ranker-v1',
            'synthetic_training': True,
        }):
            self.assertEqual(
                personalization.ranker_status(),
                (True, 'test-ranker-v1', True),
            )

    def test_ranker_status_reports_missing_model(self):
        with patch('personalization._load_bundle', return_value=None):
            self.assertEqual(personalization.ranker_status(), (False, None, False))

    def test_astro_behavior_contributes_to_astronomy_preference(self):
        from interaction_store import behavior_profile, record_interaction
        with patch.object(content_based.config, 'INTERACTION_DB_PATH', str(self.interactions)):
            record_interaction('device-astro', 'astro:2026-09-17:1', 'LIKE')
            count, preferences = behavior_profile('device-astro', self.conn)
        self.assertEqual(count, 1)
        self.assertEqual(preferences['astronomy'], 1.0)

    def test_astro_item_receives_behavior_preference(self):
        item = RecommendationOut(
            id='astro:2026-09-17:1', title='유성우', category='astronomy',
            place='전국', section='maybeToday', reason='오늘 관측',
            today_score=70, distance_km=None,
        )
        sections = SectionsOut(only_today=[], from_today=[], maybe_today=[item])
        context = personalization.PersonalizationContext(
            'device-astro', 1, {'astronomy': 1.0}, None,
        )
        with patch('personalization.content_based.content_scores', return_value={}):
            personalization.personalize_sections(context, sections, self.conn, set())
        self.assertEqual(item.behavior_preference, 1.0)
        self.assertEqual(item.today_score, 82)

    # ── 추천 이유 문구 ────────────────────────────────────────────────

    def test_reason_names_the_similar_event_from_history(self):
        from interaction_store import record_interaction
        with patch.object(content_based.config, 'INTERACTION_DB_PATH', str(self.interactions)):
            record_interaction('device-demo', 'liked', 'LIKE')
            sections = self._sections()
            context = personalization.build_context('device-demo', self.conn)
            personalization.personalize_sections(context, sections, self.conn, set())
        similar = next(i for i in sections.only_today if i.id == 'similar')
        self.assertTrue(
            similar.reason.startswith("최근 본 '야간 미디어아트 전시'와 비슷해요"),
            similar.reason,
        )
        # 시점 문구는 뒤에 그대로 이어진다 (종료일이 없으면 마지막 날 문구).
        self.assertTrue(similar.reason.endswith('오늘이 마지막 날이에요'), similar.reason)

    def test_reason_for_the_liked_event_itself_does_not_say_similar(self):
        from interaction_store import record_interaction
        with patch.object(content_based.config, 'INTERACTION_DB_PATH', str(self.interactions)):
            record_interaction('device-demo', 'similar', 'LIKE')
            sections = self._sections()
            context = personalization.build_context('device-demo', self.conn)
            personalization.personalize_sections(context, sections, self.conn, set())
        liked_again = next(i for i in sections.only_today if i.id == 'similar')
        self.assertEqual(
            liked_again.reason, '최근 관심 있게 본 전시예요 · 오늘이 마지막 날이에요',
        )

    def test_disliked_event_is_never_quoted_as_anchor(self):
        from interaction_store import record_interaction
        with patch.object(content_based.config, 'INTERACTION_DB_PATH', str(self.interactions)):
            record_interaction('device-hater', 'liked', 'DISLIKE')
            sections = self._sections()
            candidates = [(item, self.conn.execute(
                'SELECT * FROM events WHERE event_id=?', (item.id,)
            ).fetchone()) for item in sections.only_today]
            matches = content_based.content_matches('device-hater', self.conn, candidates)
        # 싫어요만 있으면 양의 취향 벡터가 없어 개인화 자체를 하지 않는다.
        self.assertEqual(matches, {})

    def test_reason_mentions_frequent_category_without_similar_history(self):
        sections = self._sections()
        context = personalization.PersonalizationContext(
            'device-fan', 3, {'스포츠': 1.0, '전시': 0.1}, None,
        )
        with patch('personalization.content_based.content_matches', return_value={}):
            personalization.personalize_sections(context, sections, self.conn, set())
        sports = next(i for i in sections.only_today if i.id == 'different')
        exhibition = next(i for i in sections.only_today if i.id == 'similar')
        self.assertEqual(sports.reason, '최근 스포츠를 자주 보셨어요 · 오늘이 마지막 날이에요')
        # 선호가 약하고 가까운 카드는 거리 근거로 넘어간다.
        self.assertEqual(exhibition.reason, '지금 위치에서 2.0km · 오늘이 마지막 날이에요')

    def test_reason_needs_enough_behavior_before_claiming_a_habit(self):
        sections = self._sections()
        context = personalization.PersonalizationContext(
            'device-once', 1, {'스포츠': 1.0}, None,
        )
        with patch('personalization.content_based.content_matches', return_value={}):
            personalization.personalize_sections(context, sections, self.conn, set())
        sports = next(i for i in sections.only_today if i.id == 'different')
        self.assertNotIn('자주 보셨어요', sports.reason)

    def test_reason_keeps_explicit_interest_and_weather_wording(self):
        sections = self._sections()
        sports = next(i for i in sections.only_today if i.id == 'different')
        sports.reason = '스포츠를 좋아하고 오늘이 마지막 날이에요'
        weather = next(i for i in sections.only_today if i.id == 'similar')
        weather.weather_last_chance = True
        weather.reason = '비 예보 전 마지막 맑은 날이에요'
        context = personalization.PersonalizationContext('device-demo', 2, {}, None)
        with patch('personalization.content_based.content_matches', return_value={}):
            personalization.personalize_sections(context, sections, self.conn, {'sports'})
        self.assertEqual(sports.reason, '스포츠를 좋아하고 오늘이 마지막 날이에요')
        self.assertEqual(weather.reason, '비 예보 전 마지막 맑은 날이에요')

    def test_guest_without_behavior_keeps_rule_reason(self):
        sections = self._sections()
        context = personalization.PersonalizationContext('device-new', 0, {}, None)
        with patch('personalization.content_based.content_matches', return_value={}):
            personalization.personalize_sections(context, sections, self.conn, set())
        self.assertTrue(all(i.reason == '오늘 종료' for i in sections.only_today))


if __name__ == '__main__':
    unittest.main()
