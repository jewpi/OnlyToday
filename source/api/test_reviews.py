"""콘텐츠 리뷰: 한 사람 한 개, 익명은 가려지고, 내 것만 지운다."""
import tempfile
import unittest
from pathlib import Path

from fastapi.testclient import TestClient

import auth_store
import config
import main
import reviews


class ReviewTests(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.original_path = config.INTERACTION_DB_PATH
        config.INTERACTION_DB_PATH = str(Path(self.temp_dir.name) / 'state.db')
        self.client = TestClient(main.app)
        self.url = '/api/v1/contents/event-1/reviews'

    def tearDown(self):
        config.INTERACTION_DB_PATH = self.original_path
        self.temp_dir.cleanup()

    def _account(self, subject='google-subject', nickname='진영'):
        return auth_store.create_account_session(
            provider='google',
            provider_subject=subject,
            nickname=nickname,
            profile_image_url='https://img.test/p.png',
            anonymous_user_id=None,
        )

    def test_anonymous_review_is_upserted_and_shown_as_mine(self):
        first = self.client.put(
            self.url, json={'userId': 'device-abc-1', 'rating': 4, 'body': '좋았어요  정말'}
        )
        self.assertEqual(first.status_code, 200, first.text)
        body = first.json()
        self.assertEqual(body['count'], 1)
        self.assertEqual(body['averageRating'], 4.0)
        self.assertTrue(body['mine']['mine'])
        self.assertEqual(body['mine']['body'], '좋았어요 정말')
        self.assertTrue(body['mine']['nickname'].startswith('익명 '))
        self.assertNotIn('device-abc-1', first.text)

        second = self.client.put(
            self.url, json={'userId': 'device-abc-1', 'rating': 2, 'body': '다시 보니 별로'}
        ).json()
        self.assertEqual(second['count'], 1)
        self.assertEqual(second['mine']['rating'], 2)
        self.assertEqual(second['mine']['id'], body['mine']['id'])

    def test_account_review_uses_nickname_and_is_first_for_its_author(self):
        session = self._account()
        headers = {'authorization': f'Bearer {session.access_token}'}
        self.client.put(self.url, json={'userId': 'device-other-1', 'rating': 5, 'body': '최고'})
        mine = self.client.put(
            self.url, json={'rating': 3, 'body': '무난'}, headers=headers
        ).json()
        self.assertEqual(mine['count'], 2)
        self.assertEqual(mine['averageRating'], 4.0)
        self.assertEqual(mine['items'][0]['nickname'], '진영')
        self.assertEqual(mine['items'][0]['profileImageUrl'], 'https://img.test/p.png')
        self.assertTrue(mine['items'][0]['mine'])
        self.assertFalse(mine['items'][1]['mine'])

        # 다른 사람이 보면 '내 것' 표시가 없고 순서는 최근 수정순이다.
        other = self.client.get(self.url, params={'userId': 'device-third-1'}).json()
        self.assertIsNone(other['mine'])
        self.assertEqual([r['mine'] for r in other['items']], [False, False])
        self.assertEqual(other['items'][0]['nickname'], '진영')

    def test_delete_removes_only_own_review(self):
        self.client.put(self.url, json={'userId': 'device-a-1', 'rating': 5, 'body': 'a'})
        self.client.put(self.url, json={'userId': 'device-b-1', 'rating': 1, 'body': 'b'})
        after = self.client.delete(self.url, params={'userId': 'device-a-1'}).json()
        self.assertEqual(after['count'], 1)
        self.assertIsNone(after['mine'])
        self.assertEqual(after['items'][0]['rating'], 1)

    def test_identity_is_required_to_write_or_delete(self):
        self.assertEqual(
            self.client.put(self.url, json={'rating': 4, 'body': 'x'}).status_code, 401
        )
        self.assertEqual(self.client.delete(self.url).status_code, 401)
        self.assertEqual(
            self.client.put(self.url, json={'userId': 'spoof', 'rating': 4}).status_code, 401
        )
        # 읽기는 누구나. 식별자가 없으면 내 것 표시만 없다.
        self.assertEqual(self.client.get(self.url).json()['count'], 0)

    def test_rating_and_length_are_validated(self):
        self.assertEqual(
            self.client.put(self.url, json={'userId': 'device-a-1', 'rating': 6}).status_code,
            422,
        )
        self.assertEqual(
            self.client.put(
                self.url, json={'userId': 'device-a-1', 'rating': 3, 'body': 'x' * 301}
            ).status_code,
            422,
        )

    def test_reviews_are_isolated_per_content(self):
        self.client.put(self.url, json={'userId': 'device-a-1', 'rating': 5, 'body': 'a'})
        other = self.client.get('/api/v1/contents/event-2/reviews').json()
        self.assertEqual(other['count'], 0)
        self.assertEqual(reviews.count(), 1)


if __name__ == '__main__':
    unittest.main()
