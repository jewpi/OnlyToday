"""동행 모집: 글 하나에 2~4명, 종료일 지나면 사라짐, 참여자만 대화."""
import tempfile
import unittest
from datetime import timedelta
from pathlib import Path

from fastapi.testclient import TestClient

import auth_store
import config
import main
import meetups
import service


class MeetupTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.original_path = config.INTERACTION_DB_PATH
        config.INTERACTION_DB_PATH = str(Path(self.temp_dir.name) / 'state.db')
        self.client = TestClient(main.app)
        self.today = service.today_kst()
        self.url = '/api/v1/contents/event-1/meetups'

    def tearDown(self):
        config.INTERACTION_DB_PATH = self.original_path
        self.temp_dir.cleanup()

    def _post(self, user='device-host-0001', **over):
        body = {'userId': user, 'capacity': 3, 'meetAt': '18:30 정문 앞',
                'note': '같이 봐요', 'endDate': self.today.isoformat()}
        body.update(over)
        return self.client.post(self.url, json=body)

    def test_host_creates_and_is_first_member(self):
        res = self._post()
        self.assertEqual(res.status_code, 201, res.text)
        body = res.json()
        self.assertEqual(body['count'], 1)
        item = body['items'][0]
        self.assertEqual((item['capacity'], item['memberCount']), (3, 1))
        self.assertTrue(item['mine'] and item['joined'])
        self.assertFalse(item['full'])
        self.assertTrue(item['hostNickname'].startswith('익명 '))
        self.assertNotIn('device-host-0001', res.text)
        # 같은 사람은 같은 콘텐츠에 두 번 못 올린다.
        self.assertEqual(self._post().status_code, 422)

    def test_join_until_full_then_conflict(self):
        meetup_id = self._post(capacity=2).json()['items'][0]['id']
        joined = self.client.post(f'/api/v1/meetups/{meetup_id}/join', params={'userId': 'device-a-0001'})
        self.assertEqual(joined.status_code, 200, joined.text)
        item = joined.json()['items'][0]
        self.assertEqual(item['memberCount'], 2)
        self.assertTrue(item['joined'] and item['full'])
        self.assertFalse(item['mine'])
        third = self.client.post(f'/api/v1/meetups/{meetup_id}/join', params={'userId': 'device-b-0001'})
        self.assertEqual(third.status_code, 409)
        # 다시 참여를 눌러도 인원이 늘지 않는다.
        again = self.client.post(f'/api/v1/meetups/{meetup_id}/join', params={'userId': 'device-a-0001'})
        self.assertEqual(again.json()['items'][0]['memberCount'], 2)

    def test_leave_and_host_leaving_closes(self):
        meetup_id = self._post().json()['items'][0]['id']
        self.client.post(f'/api/v1/meetups/{meetup_id}/join', params={'userId': 'device-a-0001'})
        left = self.client.delete(f'/api/v1/meetups/{meetup_id}/join', params={'userId': 'device-a-0001'})
        self.assertEqual(left.json()['items'][0]['memberCount'], 1)
        closed = self.client.delete(f'/api/v1/meetups/{meetup_id}/join', params={'userId': 'device-host-0001'})
        self.assertEqual(closed.json()['count'], 0)
        self.assertEqual(self.client.get(f'/api/v1/meetups/{meetup_id}/messages',
                                         params={'userId': 'device-host-0001'}).status_code, 404)

    def test_expired_meetups_disappear(self):
        yesterday = (self.today - timedelta(days=1)).isoformat()
        self.assertEqual(self._post(endDate=yesterday).status_code, 422)
        self._post(user='device-x-0001', endDate=(self.today + timedelta(days=1)).isoformat())
        self.assertEqual(self.client.get(self.url).json()['count'], 1)
        # 종료일이 지난 글은 목록에서 빠진다.
        self.assertEqual(meetups.count_open('event-1', self.today + timedelta(days=2)), 0)

    def test_messages_only_for_members_and_polling_after(self):
        meetup_id = self._post().json()['items'][0]['id']
        msg_url = f'/api/v1/meetups/{meetup_id}/messages'
        denied = self.client.get(msg_url, params={'userId': 'device-stranger-0001'})
        self.assertEqual(denied.status_code, 403)
        self.assertEqual(
            self.client.post(msg_url, json={'userId': 'device-stranger-0001', 'body': '안녕'}).status_code, 403
        )
        self.client.post(f'/api/v1/meetups/{meetup_id}/join', params={'userId': 'device-a-0001'})
        first = self.client.post(msg_url, json={'userId': 'device-host-0001', 'body': '  정문에서  봐요 '})
        self.assertEqual(first.status_code, 201, first.text)
        self.assertEqual(first.json()['body'], '정문에서 봐요')

        page = self.client.get(msg_url, params={'userId': 'device-a-0001'}).json()
        self.assertEqual([m['body'] for m in page['items']], ['정문에서 봐요'])
        self.assertFalse(page['items'][0]['mine'])
        self.assertEqual(page['memberCount'], 2)

        self.client.post(msg_url, json={'userId': 'device-a-0001', 'body': '네!'})
        newer = self.client.get(msg_url, params={'userId': 'device-a-0001', 'after': page['serverTime']}).json()
        self.assertEqual([m['body'] for m in newer['items']], ['네!'])
        self.assertTrue(newer['items'][0]['mine'])

    def test_account_host_shows_nickname(self):
        session = auth_store.create_account_session(
            provider='google', provider_subject='g-1', nickname='진영',
            profile_image_url=None, anonymous_user_id=None,
        )
        res = self.client.post(
            self.url,
            json={'capacity': 4, 'meetAt': '19시 매표소', 'note': '', 'endDate': self.today.isoformat()},
            headers={'authorization': f'Bearer {session.access_token}'},
        )
        self.assertEqual(res.status_code, 201, res.text)
        self.assertEqual(res.json()['items'][0]['hostNickname'], '진영')

    def test_validation(self):
        self.assertEqual(self._post(capacity=5).status_code, 422)
        self.assertEqual(self._post(meetAt='').status_code, 422)
        self.assertEqual(self.client.post(self.url, json={
            'capacity': 2, 'meetAt': 'x', 'endDate': self.today.isoformat()}).status_code, 401)


if __name__ == '__main__':
    unittest.main()
