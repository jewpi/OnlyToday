import sqlite3
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi import HTTPException

import auth_store
import config
import interaction_store
import main
import social_auth
from schemas import FavoriteSyncIn, InteractionIn, RecommendationOut, SocialAuthIn


class AccountPersonalizationTest(unittest.TestCase):
    def setUp(self):
        self.temp_dir = tempfile.TemporaryDirectory()
        self.original_path = config.INTERACTION_DB_PATH
        config.INTERACTION_DB_PATH = str(Path(self.temp_dir.name) / 'state.db')

    def tearDown(self):
        config.INTERACTION_DB_PATH = self.original_path
        self.temp_dir.cleanup()

    @staticmethod
    def _create_session(subject='google-subject', anonymous='device-test-12345'):
        return auth_store.create_account_session(
            provider='google',
            provider_subject=subject,
            nickname='테스트 사용자',
            profile_image_url=None,
            anonymous_user_id=anonymous,
        )

    def test_anonymous_history_moves_to_same_account_across_devices(self):
        interaction_store.record_interaction(
            'device-first-12345', 'event-1', 'CLICK'
        )
        first = self._create_session(anonymous='device-first-12345')
        interaction_store.record_interaction(
            'device-second-12345', 'event-2', 'LIKE'
        )
        second = self._create_session(anonymous='device-second-12345')

        self.assertEqual(first.user.id, second.user.id)
        conn = sqlite3.connect(config.INTERACTION_DB_PATH)
        try:
            actors = {
                row[0]
                for row in conn.execute(
                    'SELECT DISTINCT user_id FROM user_interactions'
                )
            }
        finally:
            conn.close()
        self.assertEqual(actors, {first.user.id})

    def test_authenticated_interaction_ignores_spoofed_body_user_id(self):
        session = self._create_session()
        body = InteractionIn(
            user_id='device-attacker-12345',
            content_id='event-secure',
            action='LIKE',
        )
        result = main.create_interaction(
            body,
            authorization=f'Bearer {session.access_token}',
        )

        self.assertTrue(result.accepted)
        conn = sqlite3.connect(config.INTERACTION_DB_PATH)
        try:
            actor = conn.execute(
                'SELECT user_id FROM user_interactions WHERE content_id = ?',
                ('event-secure',),
            ).fetchone()[0]
        finally:
            conn.close()
        self.assertEqual(actor, session.user.id)

    def test_invalid_session_is_rejected(self):
        with self.assertRaises(HTTPException) as raised:
            main._actor_user_id('Bearer invalid-session', None, required=True)
        self.assertEqual(raised.exception.status_code, 401)

    def test_retried_client_event_is_stored_only_once(self):
        event_id = 'client-event-retry-0001'
        first = interaction_store.record_interaction(
            'device-retry-12345',
            'event-retry',
            'CLICK',
            client_event_id=event_id,
        )
        retried = interaction_store.record_interaction(
            'device-retry-12345',
            'event-retry',
            'CLICK',
            client_event_id=event_id,
        )

        self.assertEqual(first, 1)
        self.assertEqual(retried, 0)
        conn = sqlite3.connect(config.INTERACTION_DB_PATH)
        try:
            count = conn.execute(
                'SELECT COUNT(*) FROM user_interactions '
                'WHERE client_event_id = ?',
                (event_id,),
            ).fetchone()[0]
        finally:
            conn.close()
        self.assertEqual(count, 1)

    def test_existing_interaction_db_adds_client_event_id_safely(self):
        conn = sqlite3.connect(config.INTERACTION_DB_PATH)
        try:
            conn.execute(
                '''
                CREATE TABLE user_interactions (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL,
                    content_id TEXT NOT NULL,
                    action TEXT NOT NULL,
                    occurred_at TEXT NOT NULL
                )
                '''
            )
            conn.commit()
        finally:
            conn.close()

        stored = interaction_store.record_interaction(
            'device-migrate-12345',
            'event-migrate',
            'CLICK',
            client_event_id='client-event-migrate-0001',
        )

        self.assertEqual(stored, 1)
        conn = sqlite3.connect(config.INTERACTION_DB_PATH)
        try:
            columns = {
                row[1]
                for row in conn.execute('PRAGMA table_info(user_interactions)')
            }
        finally:
            conn.close()
        self.assertIn('client_event_id', columns)

    def test_social_endpoint_uses_verified_identity(self):
        identity = social_auth.VerifiedSocialIdentity(
            provider='kakao',
            subject='kakao-subject',
            nickname='카카오 사용자',
        )
        body = SocialAuthIn(
            provider='kakao',
            credential='valid-test-credential',
            anonymous_user_id='device-kakao-12345',
        )
        with patch.object(
            main.social_auth,
            'verify_social_credential',
            return_value=identity,
        ):
            result = main.social_sign_in(body)

        self.assertTrue(result.user.id.startswith('user-'))
        self.assertEqual(result.user.provider, 'kakao')
        self.assertIsNotNone(auth_store.resolve_session(result.access_token))

    @staticmethod
    def _favorite(content_id: str, title: str) -> RecommendationOut:
        return RecommendationOut(
            id=content_id,
            title=title,
            category='exhibition',
            place='서울',
            section='onlyToday',
            reason='오늘 종료',
            today_score=90,
        )

    def test_account_favorites_merge_across_devices(self):
        first = self._create_session(anonymous='device-first-12345')
        main.sync_account_favorites(
            FavoriteSyncIn(items=[self._favorite('event-1', '첫 번째')]),
            authorization=f'Bearer {first.access_token}',
        )

        second = self._create_session(anonymous='device-second-12345')
        merged = main.sync_account_favorites(
            FavoriteSyncIn(items=[self._favorite('event-2', '두 번째')]),
            authorization=f'Bearer {second.access_token}',
        )

        self.assertEqual({item.id for item in merged.items}, {'event-1', 'event-2'})

    def test_offline_favorite_removal_does_not_reappear(self):
        session = self._create_session()
        authorization = f'Bearer {session.access_token}'
        main.sync_account_favorites(
            FavoriteSyncIn(items=[self._favorite('event-1', '지울 항목')]),
            authorization=authorization,
        )

        result = main.sync_account_favorites(
            FavoriteSyncIn(items=[], removed_ids=['event-1']),
            authorization=authorization,
        )

        self.assertEqual(result.items, [])

    def test_favorites_are_isolated_by_account(self):
        first = self._create_session(subject='first-subject')
        second = self._create_session(subject='second-subject')
        main.save_account_favorite(
            self._favorite('private-event', '첫 계정 찜'),
            authorization=f'Bearer {first.access_token}',
        )

        result = main.account_favorites(
            authorization=f'Bearer {second.access_token}',
        )

        self.assertEqual(result.items, [])


if __name__ == '__main__':
    unittest.main()
