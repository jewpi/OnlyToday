import base64
import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import config
import generated_posters
import poster_generator


class _Response:
    def __init__(self, body: dict):
        self.body = body

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return None

    def read(self):
        return json.dumps(self.body).encode("utf-8")


class GeneratedPosterTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.original = (
            config.INTERACTION_DB_PATH,
            config.POSTER_IMAGE_DIR,
            config.PUBLIC_BASE_URL,
            config.POSTER_MAX_PER_DAY,
            config.GMS_API_KEY,
            config.GMS_GEMINI_BASE_URL,
            config.GMS_IMAGE_MODEL,
        )
        root = Path(self.temp.name)
        config.INTERACTION_DB_PATH = str(root / "state.db")
        config.POSTER_IMAGE_DIR = str(root / "posters")
        config.PUBLIC_BASE_URL = "https://example.test"
        config.POSTER_MAX_PER_DAY = 2
        config.GMS_API_KEY = "test-key"
        config.GMS_GEMINI_BASE_URL = "https://gms.example/gmsapi/google"
        config.GMS_IMAGE_MODEL = "gemini-2.5-flash-image"

    def tearDown(self):
        (
            config.INTERACTION_DB_PATH,
            config.POSTER_IMAGE_DIR,
            config.PUBLIC_BASE_URL,
            config.POSTER_MAX_PER_DAY,
            config.GMS_API_KEY,
            config.GMS_GEMINI_BASE_URL,
            config.GMS_IMAGE_MODEL,
        ) = self.original
        self.temp.cleanup()

    def test_saved_poster_is_applied_only_when_source_image_is_missing(self):
        image = b"\xff\xd8\xff" + b"jpeg"
        filename = generated_posters.save("event-1", "빛의 전시", image, "model")
        missing = SimpleNamespace(
            id="event-1", title="빛의 전시", image_url=None, is_ai_generated=False
        )
        original = SimpleNamespace(
            id="event-2", title="공연", image_url="https://source.test/a.jpg",
            is_ai_generated=False,
        )
        sections = SimpleNamespace(
            only_today=[missing, original], from_today=[], maybe_today=[]
        )

        generated_posters.apply_to_sections(sections)

        self.assertEqual(
            missing.image_url,
            f"https://example.test/api/v1/generated-posters/{filename}",
        )
        self.assertTrue(missing.is_ai_generated)
        self.assertEqual(original.image_url, "https://source.test/a.jpg")
        self.assertFalse(original.is_ai_generated)

    def test_title_change_does_not_reuse_old_image(self):
        generated_posters.save("event-1", "옛 이름", b"\xff\xd8\xffjpeg", "model")
        item = SimpleNamespace(
            id="event-1", title="새 이름", image_url=None, is_ai_generated=False
        )
        sections = SimpleNamespace(only_today=[item], from_today=[], maybe_today=[])
        generated_posters.apply_to_sections(sections)
        self.assertIsNone(item.image_url)

    def test_attempt_cap_is_reserved_atomically(self):
        self.assertTrue(generated_posters.reserve_attempt("a", "A"))
        self.assertFalse(generated_posters.reserve_attempt("a", "A"))
        self.assertTrue(generated_posters.reserve_attempt("b", "B"))
        self.assertFalse(generated_posters.reserve_attempt("c", "C"))

    def test_gemini_response_image_is_decoded(self):
        image = b"\xff\xd8\xffjpeg"
        body = {"candidates": [{"content": {"parts": [{"inlineData": {
            "mimeType": "image/jpeg",
            "data": base64.b64encode(image).decode("ascii"),
        }}]}}]}
        with patch.object(
            poster_generator, "urlopen", return_value=_Response(body)
        ) as opener:
            result = poster_generator.generate("유성우", "천문", "전국")
        self.assertEqual(result, image)
        request = opener.call_args.args[0]
        self.assertEqual(
            request.full_url,
            "https://gms.example/gmsapi/google/v1beta/models/"
            "gemini-2.5-flash-image:generateContent",
        )
        self.assertEqual(request.get_header("X-goog-api-key"), "test-key")
        payload = json.loads(request.data.decode("utf-8"))
        self.assertEqual(
            payload["generationConfig"]["responseModalities"], ["TEXT", "IMAGE"]
        )
        self.assertNotIn("responseFormat", payload["generationConfig"])


if __name__ == "__main__":
    unittest.main()
