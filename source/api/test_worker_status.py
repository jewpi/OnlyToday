"""워커 상태 기록: health 가 서버 밖에서 워커의 생사와 키 유무를 읽는다."""
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import blurb_worker
import config
import poster_worker
import worker_status


class WorkerStatusTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        patcher = patch.object(
            config, "INTERACTION_DB_PATH", str(Path(self.temp.name) / "state.db")
        )
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_unknown_worker_has_no_status(self):
        self.assertIsNone(worker_status.read(worker_status.POSTER))

    def test_report_overwrites_previous_run(self):
        worker_status.report(worker_status.POSTER, key_configured=False, note="GMS_API_KEY 없음")
        worker_status.report(
            worker_status.POSTER, key_configured=True, candidates=12, attempted=5, generated=4,
        )
        status = worker_status.read(worker_status.POSTER)
        self.assertTrue(status["key_configured"])
        self.assertEqual((status["candidates"], status["attempted"], status["generated"]), (12, 5, 4))
        self.assertIsNone(status["note"])
        self.assertRegex(status["ran_at"], r"^\d{4}-\d{2}-\d{2}T")

    def test_note_is_trimmed(self):
        worker_status.report(worker_status.BLURB, key_configured=True, note="x" * 1000)
        self.assertEqual(len(worker_status.read(worker_status.BLURB)["note"]), 300)

    def test_workers_record_missing_key_without_touching_the_api(self):
        with patch.object(config, "GMS_API_KEY", ""):
            self.assertEqual(poster_worker.run_once(), (0, 0))
            self.assertEqual(blurb_worker.run_once(), (0, 0))
        for worker in (worker_status.POSTER, worker_status.BLURB):
            status = worker_status.read(worker)
            self.assertFalse(status["key_configured"], worker)
            self.assertEqual(status["note"], "GMS_API_KEY 없음")

    def test_dry_run_leaves_no_status(self):
        with patch.object(config, "GMS_API_KEY", ""), \
                patch("poster_worker.candidates", return_value=[]):
            poster_worker.run_once(dry_run=True)
        self.assertIsNone(worker_status.read(worker_status.POSTER))


if __name__ == "__main__":
    unittest.main()
