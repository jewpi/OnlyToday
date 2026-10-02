'''Weather batch checks for outdoor-only rain and heatwave penalties.'''

import json
import sqlite3
import unittest
from datetime import date

from enrichers.weather.base import DailyWeather, WeatherProvider
from enrichers.weather.judge import OUTDOOR_CATEGORIES
from enrichers.weather.verdict import build
from storage import db


class RainyProvider(WeatherProvider):
    def get_forecast(self, lat: float, lng: float, target: date) -> DailyWeather:
        return DailyWeather(
            target_date=target,
            rain_expected=True,
            rain_probability=0.8,
            temp_min=22.0,
            temp_max=28.0,
            summary='비',
        )


class WeatherVerdictTests(unittest.TestCase):
    def setUp(self):
        self.conn = sqlite3.connect(':memory:')
        self.conn.row_factory = sqlite3.Row
        self.conn.executescript(
            '''
            CREATE TABLE events (
                event_id TEXT PRIMARY KEY, title TEXT, category TEXT,
                start_date TEXT, end_date TEXT, lat REAL, lng REAL,
                payload TEXT
            );
            CREATE TABLE weather_verdict (
                event_id TEXT NOT NULL, base_date TEXT NOT NULL,
                is_last_chance INTEGER NOT NULL, reason TEXT NOT NULL,
                is_adverse_today INTEGER NOT NULL DEFAULT 0,
                rain_expected INTEGER NOT NULL DEFAULT 0,
                heatwave INTEGER NOT NULL DEFAULT 0,
                adverse_reason TEXT, computed_at TEXT NOT NULL,
                PRIMARY KEY(event_id, base_date)
            );
            '''
        )
        self.addCleanup(self.conn.close)

    def test_explicit_indoor_event_is_not_weather_penalized(self):
        today = date(2026, 9, 17)
        outdoor_category = next(iter(OUTDOOR_CATEGORIES))
        rows = [
            (
                'outdoor', '야외 행사', outdoor_category, today.isoformat(),
                today.isoformat(), 37.5, 127.0,
                json.dumps({'is_outdoor': True}),
            ),
            (
                'indoor', '실내 행사', outdoor_category, today.isoformat(),
                today.isoformat(), 37.5, 127.0,
                json.dumps({'is_outdoor': False}),
            ),
        ]
        self.conn.executemany('INSERT INTO events VALUES (?,?,?,?,?,?,?,?)', rows)

        stats = build(
            self.conn,
            RainyProvider(),
            today=today,
            horizon_days=4,
            verbose=False,
        )

        verdicts = self.conn.execute(
            'SELECT * FROM weather_verdict ORDER BY event_id'
        ).fetchall()
        self.assertEqual(stats['targets'], 1)
        self.assertEqual(len(verdicts), 1)
        self.assertEqual(verdicts[0]['event_id'], 'outdoor')
        self.assertEqual(verdicts[0]['is_adverse_today'], 1)
        self.assertEqual(verdicts[0]['rain_expected'], 1)
        self.assertEqual(verdicts[0]['heatwave'], 0)

    def test_old_weather_table_is_migrated_without_data_loss(self):
        conn = sqlite3.connect(':memory:')
        self.addCleanup(conn.close)
        conn.executescript(
            '''
            CREATE TABLE quarantine (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                source TEXT NOT NULL, missing_fields TEXT NOT NULL,
                reason TEXT, raw_data TEXT NOT NULL,
                quarantined_at TEXT NOT NULL, fingerprint TEXT
            );
            CREATE TABLE weather_verdict (
                event_id TEXT NOT NULL, base_date TEXT NOT NULL,
                is_last_chance INTEGER NOT NULL, reason TEXT NOT NULL,
                computed_at TEXT NOT NULL,
                PRIMARY KEY(event_id, base_date)
            );
            INSERT INTO weather_verdict VALUES (
                'legacy', '2026-09-17', 1, '기존 판정', '2026-09-17T00:00:00'
            );
            '''
        )

        db._migrate(conn)

        columns = {
            row[1] for row in conn.execute('PRAGMA table_info(weather_verdict)')
        }
        self.assertTrue({
            'is_adverse_today', 'rain_expected', 'heatwave', 'adverse_reason'
        }.issubset(columns))
        row = conn.execute(
            'SELECT * FROM weather_verdict WHERE event_id=?', ('legacy',)
        ).fetchone()
        self.assertIsNotNone(row)

    def test_long_running_outdoor_event_starting_today_is_included(self):
        today = date(2026, 9, 17)
        outdoor_category = next(iter(OUTDOOR_CATEGORIES))
        self.conn.execute(
            'INSERT INTO events VALUES (?,?,?,?,?,?,?,?)',
            (
                'long-running', '오늘 시작하는 장기 야외 행사', outdoor_category,
                today.isoformat(), date(2026, 10, 17).isoformat(),
                37.5, 127.0, json.dumps({'is_outdoor': True}),
            ),
        )

        stats = build(
            self.conn,
            RainyProvider(),
            today=today,
            horizon_days=4,
            verbose=False,
        )

        row = self.conn.execute(
            'SELECT * FROM weather_verdict WHERE event_id=?', ('long-running',)
        ).fetchone()
        self.assertEqual(stats['targets'], 1)
        self.assertIsNotNone(row)
        self.assertEqual(row['is_adverse_today'], 1)

    def test_future_event_is_not_judged_as_available_today(self):
        today = date(2026, 9, 17)
        outdoor_category = next(iter(OUTDOOR_CATEGORIES))
        self.conn.execute(
            'INSERT INTO events VALUES (?,?,?,?,?,?,?,?)',
            (
                'future', '아직 시작하지 않은 야외 행사', outdoor_category,
                date(2026, 9, 18).isoformat(), date(2026, 9, 19).isoformat(),
                37.5, 127.0, json.dumps({'is_outdoor': True}),
            ),
        )
        self.conn.execute(
            '''INSERT INTO weather_verdict(
                   event_id, base_date, is_last_chance, reason,
                   computed_at
               ) VALUES (?,?,?,?,?)''',
            ('future', today.isoformat(), 1, '이전 실행의 오래된 판정', ''),
        )
        self.conn.commit()

        stats = build(
            self.conn,
            RainyProvider(),
            today=today,
            horizon_days=4,
            verbose=False,
        )

        self.assertEqual(stats['targets'], 0)
        self.assertIsNone(self.conn.execute(
            'SELECT 1 FROM weather_verdict WHERE event_id=?', ('future',)
        ).fetchone())


if __name__ == '__main__':
    unittest.main()
