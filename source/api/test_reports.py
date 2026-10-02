"""신고: 한 사람 한 번, 세 번 쌓이면 목록에서 숨김, 쓴 사람에게는 보임."""
import tempfile
import unittest
from pathlib import Path

from fastapi.testclient import TestClient

import config
import main
import service


class ReportTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.original_path = config.INTERACTION_DB_PATH
        config.INTERACTION_DB_PATH = str(Path(self.temp_dir.name) / 'state.db')
        self.client = TestClient(main.app)

    def tearDown(self):
        config.INTERACTION_DB_PATH = self.original_path
        self.temp_dir.cleanup()

    def _report(self, target_type, target_id, user, reason='spam', detail=''):
        return self.client.post('/api/v1/reports', json={
            'userId': user, 'targetType': target_type, 'targetId': target_id,
            'reason': reason, 'detail': detail,
        })

    def test_report_is_idempotent_per_reporter_and_hides_at_threshold(self):
        review_url = '/api/v1/contents/event-1/reviews'
        rid = self.client.put(
            review_url, json={'userId': 'device-author-0001', 'rating': 1, 'body': '광고 링크'}
        ).json()['mine']['id']

        first = self._report('review', rid, 'device-a-0001', detail='  스팸  링크 ')
        self.assertEqual(first.status_code, 201, first.text)
        self.assertEqual(first.json(), {'reported': True, 'hidden': False})
        # 같은 사람이 다시 신고해도 하나로 친다.
        self._report('review', rid, 'device-a-0001', reason='abuse')
        self._report('review', rid, 'device-b-0001')
        self.assertEqual(self.client.get(review_url).json()['count'], 1)
        self.assertEqual(len(self.client.get(review_url).json()['items']), 1)

        third = self._report('review', rid, 'device-c-0001')
        self.assertTrue(third.json()['hidden'])
        # 남에게는 숨고, 쓴 사람에게는 그대로 보인다.
        others = self.client.get(review_url, params={'userId': 'device-z-0001'}).json()
        self.assertEqual(others['items'], [])
        mine = self.client.get(review_url, params={'userId': 'device-author-0001'}).json()
        self.assertEqual(len(mine['items']), 1)

    def test_hidden_meetup_and_message(self):
        today = service.today_kst().isoformat()
        url = '/api/v1/contents/event-1/meetups'
        mid = self.client.post(url, json={
            'userId': 'device-host-0001', 'capacity': 3, 'meetAt': '18시', 'endDate': today,
        }).json()['items'][0]['id']
        self.client.post(f'/api/v1/meetups/{mid}/join', params={'userId': 'device-m-0001'})
        msg = self.client.post(f'/api/v1/meetups/{mid}/messages',
                               json={'userId': 'device-host-0001', 'body': '욕설'}).json()

        for u in ('device-a-0001', 'device-b-0001', 'device-c-0001'):
            self._report('meetup', mid, u, reason='inappropriate')
            self._report('meetup_message', msg['id'], u, reason='abuse')

        # 구경하는 사람에게는 글이 안 보이고, 참여자에게는 보인다.
        self.assertEqual(self.client.get(url, params={'userId': 'device-z-0001'}).json()['count'], 0)
        self.assertEqual(self.client.get(url, params={'userId': 'device-m-0001'}).json()['count'], 1)
        # 참여자가 방을 보면 신고된 메시지는 빠지고, 쓴 사람에게는 남는다.
        member_view = self.client.get(f'/api/v1/meetups/{mid}/messages', params={'userId': 'device-m-0001'}).json()
        self.assertEqual(member_view['items'], [])
        host_view = self.client.get(f'/api/v1/meetups/{mid}/messages', params={'userId': 'device-host-0001'}).json()
        self.assertEqual([m['body'] for m in host_view['items']], ['욕설'])

    def test_validation_and_identity(self):
        self.assertEqual(self._report('movie', 'x', 'device-a-0001').status_code, 422)
        self.assertEqual(self._report('review', 'x', 'device-a-0001', reason='meh').status_code, 422)
        no_id = self.client.post('/api/v1/reports', json={
            'targetType': 'review', 'targetId': 'x', 'reason': 'spam'})
        self.assertEqual(no_id.status_code, 401)
        self.assertEqual(self.client.get('/api/v1/health').json()['reportsTotal'], 0)


if __name__ == '__main__':
    unittest.main()
