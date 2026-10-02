"""고정 큐레이션: 날씨와 무관하게 '오늘만?' 에 붙고, until 이 지나면 사라진다."""
import json
import tempfile
import unittest
from datetime import date
from pathlib import Path

import pinned
from service import haversine_km

SEOUL = (37.5665, 126.9780)


def _write(tmp: Path, entries) -> Path:
    path = tmp / "pinned.json"
    path.write_text(json.dumps(entries, ensure_ascii=False), encoding="utf-8")
    return path


class PinnedTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_builds_maybe_today_items_with_distance_and_score(self):
        path = _write(self.dir, [{
            "id": "pinned:test:flower", "title": "꽃무릇", "category": "nature",
            "place": "길상사", "lat": 37.6003, "lng": 126.9958,
            "reason": "이번 주가 마지막", "badge": "이번 주 마지막",
            "weather_reason": "비 오면 져요", "days_left": 1, "until": "2099-01-01",
        }, {
            "id": "pinned:test:saturn", "title": "달과 토성", "category": "astronomy",
            "place": "전국", "lat": None, "lng": None, "badge": "오늘 밤 관측",
        }])
        today = date(2026, 9, 28)
        out = pinned.items(today, SEOUL, {"nature"}, haversine_km=haversine_km, path=path)
        self.assertEqual([i.id for i in out], ["pinned:test:flower", "pinned:test:saturn"])

        flower, saturn = out
        self.assertEqual(flower.section, "maybeToday")
        self.assertTrue(flower.weather_last_chance and flower.is_highlighted)
        self.assertEqual(flower.end_date, date(2026, 9, 29))
        self.assertAlmostEqual(flower.distance_km, 4.1, delta=0.5)
        # 관심 카테고리 가점(+8) 이 거리 감점보다 커서 90 을 넘는다.
        self.assertGreater(flower.today_score, 90)
        self.assertEqual(flower.weather_reason, "비 오면 져요")

        self.assertIsNone(saturn.distance_km)
        self.assertIsNone(saturn.end_date)
        self.assertEqual(saturn.place, "전국")
        self.assertEqual(saturn.today_score, 90)

    def test_until_and_invalid_entries(self):
        path = _write(self.dir, [
            {"id": "pinned:old", "title": "지난 것", "category": "nature", "until": "2026-09-27"},
            {"id": "pinned:bad-cat", "title": "모르는 카테고리", "category": "movie"},
            {"id": "", "title": "id 없음", "category": "nature"},
            {"id": "pinned:ok", "title": "살아있음", "category": "nature", "until": "2026-09-28"},
        ])
        out = pinned.items(date(2026, 9, 28), SEOUL, set(), haversine_km=haversine_km, path=path)
        self.assertEqual([i.id for i in out], ["pinned:ok"])

    def test_repo_image_is_served_and_marked_ai(self):
        path = _write(self.dir, [
            {"id": "pinned:a", "title": "고정 이미지", "category": "nature",
             "image_file": "kkotmurut-ansan.jpg"},
            {"id": "pinned:b", "title": "없는 파일", "category": "nature",
             "image_file": "no-such-file.jpg"},
            {"id": "pinned:c", "title": "경로 탈출 시도", "category": "nature",
             "image_file": "../pinned_maybe_today.json"},
        ])
        out = pinned.items(date(2026, 9, 28), SEOUL, set(), haversine_km=haversine_km, path=path)
        served, missing, escaped = out
        self.assertTrue(served.image_url.endswith("/api/v1/pinned-images/kkotmurut-ansan.jpg"))
        self.assertTrue(served.is_ai_generated)
        # 없는 파일이나 경로 탈출은 그림 없이 나간다(앱이 기본 일러스트를 쓴다).
        self.assertIsNone(missing.image_url)
        self.assertFalse(missing.is_ai_generated)
        self.assertIsNone(escaped.image_url)
        self.assertIsNone(pinned.image_path("../pinned_maybe_today.json"))

    def test_shipped_flower_cards_keep_their_images(self):
        out = pinned.items(date(2026, 9, 28), SEOUL, set(), haversine_km=haversine_km)
        flowers = [i for i in out if "꽃무릇" in i.title]
        self.assertEqual(len(flowers), 3)
        for item in flowers:
            self.assertTrue(item.is_ai_generated, item.title)
            name = item.image_url.rsplit("/", 1)[-1]
            self.assertIsNotNone(pinned.image_path(name), name)

    def test_missing_or_broken_file_is_empty(self):
        self.assertEqual(pinned.load(self.dir / "none.json"), [])
        broken = self.dir / "broken.json"
        broken.write_text("{not json", encoding="utf-8")
        self.assertEqual(pinned.load(broken), [])

    def test_shipped_file_is_valid_and_pinned_for_the_demo(self):
        entries = pinned.load()
        self.assertGreaterEqual(len(entries), 4)
        out = pinned.items(date(2026, 9, 28), SEOUL, set(), haversine_km=haversine_km)
        titles = " ".join(i.title for i in out)
        self.assertIn("꽃무릇", titles)
        self.assertIn("토성", titles)
        self.assertTrue(all(i.section == "maybeToday" for i in out))


if __name__ == "__main__":
    unittest.main()
