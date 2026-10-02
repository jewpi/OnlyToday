"""검색 문장 해석: 키 없으면 이해 못함, 모델 출력은 검증 뒤에만 쓴다."""
import io
import json
import unittest
from unittest.mock import patch

import config
import search_intent
from search_intent import SearchIntent


def _gemini_body(text: str) -> bytes:
    return json.dumps(
        {"candidates": [{"content": {"parts": [{"text": text}]}}]}
    ).encode("utf-8")


class _Response(io.BytesIO):
    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()
        return False


class NormalizeTests(unittest.TestCase):
    def test_keeps_only_known_categories_and_trims_keywords(self):
        intent = search_intent.normalize({
            "category": "musical",
            "keywords": ["  청계천 ", "청계천", "x" * 40, 3, "재즈"],
            "maxDistanceKm": 5,
            "understood": True,
        })
        self.assertEqual(intent.category, "musical")
        self.assertEqual(intent.keywords, ["청계천", "x" * 20, "재즈"])
        self.assertEqual(intent.max_distance_km, 5.0)
        self.assertTrue(intent.understood)
        self.assertEqual(intent.source, "gemini")

    def test_unknown_category_and_bad_distance_are_dropped(self):
        intent = search_intent.normalize({
            "category": "movie", "keywords": [], "maxDistanceKm": -3,
        })
        self.assertIsNone(intent.category)
        self.assertIsNone(intent.max_distance_km)
        self.assertFalse(intent.understood)

    def test_model_saying_not_understood_wins(self):
        intent = search_intent.normalize({"category": "festival", "understood": False})
        self.assertFalse(intent.understood)

    def test_parses_fenced_json(self):
        intent = search_intent.parse_response_text(
            '```json\n{"category": "exhibition", "keywords": ["빛"], "understood": true}\n```'
        )
        self.assertEqual((intent.category, intent.keywords), ("exhibition", ["빛"]))

    def test_non_json_is_an_error(self):
        with self.assertRaises(search_intent.SearchIntentError):
            search_intent.parse_response_text("잘 모르겠어요")


class InterpretTests(unittest.TestCase):
    def test_without_key_returns_not_understood_without_network(self):
        with patch.object(config, "GMS_API_KEY", ""), \
                patch("search_intent.urlopen") as network:
            intent = search_intent.interpret("나는 오늘 뮤지컬이 보고싶어")
        network.assert_not_called()
        self.assertEqual(intent, SearchIntent(understood=False, source="none"))

    def test_calls_gemini_and_normalizes(self):
        body = _gemini_body(
            '{"category": "festival", "keywords": ["청계천"], "maxDistanceKm": 5, "understood": true}'
        )
        with patch.object(config, "GMS_API_KEY", "k"), \
                patch("search_intent.urlopen", return_value=_Response(body)) as network:
            intent = search_intent.interpret("청계천 근처에 축제 있어?")
        self.assertEqual(intent.category, "festival")
        self.assertEqual(intent.keywords, ["청계천"])
        self.assertEqual(intent.max_distance_km, 5.0)
        request = network.call_args.args[0]
        payload = json.loads(request.data.decode("utf-8"))
        self.assertEqual(
            payload["generationConfig"]["responseMimeType"], "application/json"
        )
        self.assertIn("청계천 근처에 축제 있어?", payload["contents"][0]["parts"][0]["text"])

    def test_empty_query_is_not_understood(self):
        with patch.object(config, "GMS_API_KEY", "k"):
            self.assertFalse(search_intent.interpret("   ").understood)


class EndpointTests(unittest.TestCase):
    def test_endpoint_degrades_gracefully_without_key(self):
        from fastapi.testclient import TestClient
        import main

        with patch.object(config, "GMS_API_KEY", ""):
            response = TestClient(main.app).post(
                "/api/v1/search/intent", json={"query": "애들이랑 볼 만한 거"}
            )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.json(),
            {"understood": False, "category": None, "keywords": [],
             "maxDistanceKm": None, "source": "none"},
        )

    def test_endpoint_rejects_empty_query(self):
        from fastapi.testclient import TestClient
        import main

        response = TestClient(main.app).post("/api/v1/search/intent", json={"query": ""})
        self.assertEqual(response.status_code, 422)


if __name__ == "__main__":
    unittest.main()
