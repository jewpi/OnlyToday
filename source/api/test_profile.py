"""표시 이름: 익명·계정 모두 바꿀 수 있고, 남긴 글에 반영되며, 재로그인에도 유지."""
import tempfile
import unittest
from pathlib import Path

from fastapi.testclient import TestClient

import auth_store
import config
import main
import service


class ProfileTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.original_path = config.INTERACTION_DB_PATH
        config.INTERACTION_DB_PATH = str(Path(self.temp_dir.name) / 'state.db')
        self.client = TestClient(main.app)

    def tearDown(self):
        config.INTERACTION_DB_PATH = self.original_path
        self.temp_dir.cleanup()

    def test_anonymous_nickname_applies_to_new_and_existing_posts(self):
        review_url = '/api/v1/contents/event-1/reviews'
        before = self.client.put(review_url, json={'userId': 'device-a-0001', 'rating': 4, 'body': 'good'}).json()
        self.assertTrue(before['mine']['nickname'].startswith('익명 '))

        default = self.client.get('/api/v1/profile', params={'userId': 'device-a-0001'}).json()
        self.assertFalse(default['custom'])
        self.assertTrue(default['anonymous'])

        res = self.client.put('/api/v1/profile', json={'userId': 'device-a-0001', 'nickname': '  전시  러버 '})
        self.assertEqual(res.status_code, 200, res.text)
        self.assertEqual(res.json(), {'nickname': '전시 러버', 'custom': True, 'anonymous': True})

        # 이미 남긴 리뷰의 이름이 바뀌고, 새 글도 그 이름으로 남는다.
        after = self.client.get(review_url, params={'userId': 'device-a-0001'}).json()
        self.assertEqual(after['mine']['nickname'], '전시 러버')
        today = service.today_kst().isoformat()
        meetup = self.client.post('/api/v1/contents/event-1/meetups', json={
            'userId': 'device-a-0001', 'capacity': 2, 'meetAt': '18시', 'endDate': today,
        }).json()
        self.assertEqual(meetup['items'][0]['hostNickname'], '전시 러버')

    def test_account_nickname_survives_relogin(self):
        session = auth_store.create_account_session(
            provider='google', provider_subject='g-1', nickname='구글이름',
            profile_image_url=None, anonymous_user_id=None,
        )
        headers = {'authorization': f'Bearer {session.access_token}'}
        res = self.client.put('/api/v1/profile', json={'nickname': '내이름'}, headers=headers)
        self.assertEqual(res.json(), {'nickname': '내이름', 'custom': True, 'anonymous': False})
        self.assertEqual(self.client.get('/api/v1/auth/me', headers=headers).json()['nickname'], '내이름')

        again = auth_store.create_account_session(
            provider='google', provider_subject='g-1', nickname='구글이름',
            profile_image_url=None, anonymous_user_id=None,
        )
        self.assertEqual(again.user.nickname, '내이름')
        profile = self.client.get('/api/v1/profile', headers={'authorization': f'Bearer {again.access_token}'}).json()
        self.assertEqual(profile, {'nickname': '내이름', 'custom': True, 'anonymous': False})

    def test_validation(self):
        def put(nick):
            return self.client.put('/api/v1/profile', json={'userId': 'device-a-0001', 'nickname': nick})
        self.assertEqual(put('a').status_code, 422)
        self.assertEqual(put('x' * 13).status_code, 422)
        self.assertEqual(put('익명 1234').status_code, 422)
        self.assertEqual(put('한글 이름 12').status_code, 200)
        self.assertEqual(
            self.client.put('/api/v1/profile', json={'nickname': '누구'}).status_code, 401
        )


if __name__ == '__main__':
    unittest.main()
