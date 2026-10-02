'''Regression checks for weather-verdict candidate and score integration.'''

import json
import sqlite3
import unittest
from datetime import date, timedelta

import pinned
import service


class WeatherRecommendationTests(unittest.TestCase):
    def setUp(self):
        # 고정 큐레이션 카드가 섞이면 '오늘만?' 개수 검증이 흔들린다. 이 테스트는
        # 날씨 승격만 본다.
        self._pinned_path = pinned.PATH
        pinned.PATH = pinned.Path('__no_pinned__.json')
        self.conn = sqlite3.connect(':memory:')
        self.conn.row_factory = sqlite3.Row
        self.conn.executescript(
            '''
            CREATE TABLE events (
                event_id TEXT PRIMARY KEY, title TEXT, category TEXT,
                start_date TEXT, end_date TEXT, lat REAL, lng REAL,
                source TEXT, source_url TEXT, payload TEXT,
                crawled_at TEXT, updated_at TEXT
            );
            CREATE TABLE weather_verdict (
                event_id TEXT, base_date TEXT, is_last_chance INTEGER,
                reason TEXT, computed_at TEXT,
                is_adverse_today INTEGER NOT NULL DEFAULT 0,
                rain_expected INTEGER NOT NULL DEFAULT 0,
                heatwave INTEGER NOT NULL DEFAULT 0,
                adverse_reason TEXT,
                PRIMARY KEY(event_id, base_date)
            );
            '''
        )
        self.addCleanup(self.conn.close)

    def tearDown(self):
        pinned.PATH = self._pinned_path

    def test_promoted_weather_event_has_explicit_signal_and_bonus(self):
        today = date(2026, 9, 17)
        event_id = 'weather-festival'
        payload = json.dumps({
            'location_name': '서울광장',
            'tags': [],
        }, ensure_ascii=False)
        self.conn.execute(
            'INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
            (
                event_id, '날씨 축제', '축제', today.isoformat(),
                (today + timedelta(days=1)).isoformat(), 37.5665, 126.9780,
                'test', 'https://example.com', payload, '', '',
            ),
        )
        reason = '내일부터 관람 불가 예보 (09/18 비, 강수확률 80%)'
        self.conn.execute(
            '''INSERT INTO weather_verdict(
                   event_id, base_date, is_last_chance, reason, computed_at
               ) VALUES (?,?,?,?,?)''',
            (event_id, today.isoformat(), 1, reason, ''),
        )
        self.conn.commit()

        items, notes = service.maybe_today(
            self.conn,
            today,
            (37.5665, 126.9780),
            set(),
        )

        self.assertEqual(notes, [])
        self.assertEqual(len(items), 1)
        item = items[0]
        self.assertTrue(item.weather_last_chance)
        self.assertEqual(item.weather_reason, reason)
        self.assertEqual(item.today_score, service.SECTION_BASE['maybeToday'] + 4)

    def test_rain_penalizes_only_outdoor_event(self):
        today = date(2026, 9, 17)
        for event_id, title, category, is_outdoor in (
            ('outdoor', '야외 축제', '축제', True),
            ('indoor', '실내 전시', '전시', False),
        ):
            payload = json.dumps({
                'location_name': '서울',
                'tags': [],
                'is_outdoor': is_outdoor,
            }, ensure_ascii=False)
            self.conn.execute(
                'INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
                (
                    event_id, title, category, today.isoformat(), today.isoformat(),
                    37.5665, 126.9780, 'test', 'https://example.com',
                    payload, '', '',
                ),
            )
        self.conn.execute(
            '''INSERT INTO weather_verdict(
                   event_id, base_date, is_last_chance, reason, computed_at,
                   is_adverse_today, rain_expected, heatwave, adverse_reason
               ) VALUES (?,?,?,?,?,?,?,?,?)''',
            (
                'outdoor', today.isoformat(), 0, '오늘 비', '',
                1, 1, 0, '비 예보(강수확률 80%)',
            ),
        )
        self.conn.commit()

        items = service.only_today(
            self.conn, today, (37.5665, 126.9780), set()
        )

        self.assertEqual([item.id for item in items], ['indoor', 'outdoor'])
        outdoor = next(item for item in items if item.id == 'outdoor')
        indoor = next(item for item in items if item.id == 'indoor')
        self.assertTrue(outdoor.weather_adverse)
        self.assertEqual(outdoor.weather_penalty, service.RAIN_PENALTY)
        self.assertFalse(indoor.weather_adverse)
        self.assertEqual(indoor.weather_penalty, 0)
        self.assertEqual(indoor.today_score - outdoor.today_score, service.RAIN_PENALTY)

    def test_heatwave_penalty_is_lower_than_rain_and_combined_is_highest(self):
        self.assertEqual(
            service._weather_penalty(rain_expected=False, heatwave=True),
            service.HEATWAVE_PENALTY,
        )
        self.assertEqual(
            service._weather_penalty(rain_expected=True, heatwave=False),
            service.RAIN_PENALTY,
        )
        self.assertEqual(
            service._weather_penalty(rain_expected=True, heatwave=True),
            service.RAIN_HEATWAVE_PENALTY,
        )

    def test_explicit_indoor_flag_blocks_penalty_even_if_verdict_exists(self):
        today = date(2026, 9, 17)
        payload = json.dumps({
            'location_name': '실내 공연장',
            'tags': [],
            'is_outdoor': False,
        }, ensure_ascii=False)
        self.conn.execute(
            'INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
            (
                'indoor-festival', '실내 축제', '축제', today.isoformat(),
                today.isoformat(), 37.5665, 126.9780, 'test',
                'https://example.com', payload, '', '',
            ),
        )
        self.conn.execute(
            '''INSERT INTO weather_verdict(
                   event_id, base_date, is_last_chance, reason, computed_at,
                   is_adverse_today, rain_expected, heatwave, adverse_reason
               ) VALUES (?,?,?,?,?,?,?,?,?)''',
            (
                'indoor-festival', today.isoformat(), 0, '오늘 비', '',
                1, 1, 0, '비 예보(강수확률 80%)',
            ),
        )
        self.conn.commit()

        item = service.only_today(
            self.conn, today, (37.5665, 126.9780), set()
        )[0]
        self.assertFalse(item.weather_adverse)
        self.assertEqual(item.weather_penalty, 0)

    def test_old_weather_schema_remains_compatible_during_rollout(self):
        conn = sqlite3.connect(':memory:')
        conn.row_factory = sqlite3.Row
        self.addCleanup(conn.close)
        conn.executescript(
            '''
            CREATE TABLE events (
                event_id TEXT PRIMARY KEY, title TEXT, category TEXT,
                start_date TEXT, end_date TEXT, lat REAL, lng REAL,
                source TEXT, source_url TEXT, payload TEXT,
                crawled_at TEXT, updated_at TEXT
            );
            CREATE TABLE weather_verdict (
                event_id TEXT, base_date TEXT, is_last_chance INTEGER,
                reason TEXT, computed_at TEXT,
                PRIMARY KEY(event_id, base_date)
            );
            '''
        )
        today = date(2026, 9, 17)
        conn.execute(
            'INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
            (
                'legacy', '기존 행사', '축제', today.isoformat(),
                today.isoformat(), 37.5665, 126.9780, 'test',
                'https://example.com', '{}', '', '',
            ),
        )
        conn.commit()

        items = service.only_today(
            conn, today, (37.5665, 126.9780), set()
        )
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0].weather_penalty, 0)

    def test_maybe_today_excludes_event_that_has_not_started(self):
        today = date(2026, 9, 17)
        payload = json.dumps({
            'location_name': '서울', 'tags': [], 'is_outdoor': True,
        }, ensure_ascii=False)
        self.conn.execute(
            'INSERT INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
            (
                'future', '내일 시작 행사', '축제',
                (today + timedelta(days=1)).isoformat(),
                (today + timedelta(days=2)).isoformat(),
                37.5665, 126.9780, 'test', 'https://example.com',
                payload, '', '',
            ),
        )
        self.conn.execute(
            '''INSERT INTO weather_verdict(
                   event_id, base_date, is_last_chance, reason, computed_at
               ) VALUES (?,?,?,?,?)''',
            ('future', today.isoformat(), 1, '이후 비 예보', ''),
        )
        self.conn.commit()

        items, _ = service.maybe_today(
            self.conn, today, (37.5665, 126.9780), set()
        )
        self.assertFalse(any(item.id == 'future' for item in items))


if __name__ == '__main__':
    unittest.main()
