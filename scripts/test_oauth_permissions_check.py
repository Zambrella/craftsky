import copy
import importlib.machinery
import importlib.util
import io
import json
import unittest
from pathlib import Path
from unittest.mock import patch

path = Path(__file__).with_name('oauth-permissions-check')
loader = importlib.machinery.SourceFileLoader('oauth_permissions_check', str(path))
spec = importlib.util.spec_from_loader(loader.name, loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)

CHAT_METHODS = '''chat.bsky.actor.getStatus
chat.bsky.convo.listConvos
chat.bsky.convo.listConvoRequests
chat.bsky.convo.getConvo
chat.bsky.convo.getMessages
chat.bsky.convo.getConvoAvailability
chat.bsky.convo.getConvoForMembers
chat.bsky.convo.sendMessage
chat.bsky.convo.addReaction
chat.bsky.convo.removeReaction
chat.bsky.convo.deleteMessageForSelf
chat.bsky.convo.updateRead
chat.bsky.convo.acceptConvo
chat.bsky.convo.muteConvo
chat.bsky.convo.unmuteConvo
chat.bsky.convo.leaveConvo
chat.bsky.convo.getLog
chat.bsky.notification.getPreferences
chat.bsky.notification.putPreferences'''.split()
CHAT_SCOPES = [f'rpc:{method}?aud=did:web:api.bsky.chat%23bsky_chat' for method in CHAT_METHODS] + [
    'rpc:com.atproto.moderation.createReport?aud=did:plc:ar7c4by46qjdydhdevvrndac%23atproto_labeler',
    'repo:chat.bsky.actor.declaration?action=create&action=update',
]
BLUESKY_CREATE_SCOPE = 'repo:app.bsky.feed.post?action=create'


class PermissionVerificationTests(unittest.TestCase):
    def setUp(self):
        self.expected = json.loads(module.source('lexicon/social/craftsky/authFull.json', None))
        self.scopes = module.production_scopes()
        self.record = {'value': {'$type': 'com.atproto.lexicon.schema', **self.expected}}
        self.advertised_scopes = self.scopes.split() + CHAT_SCOPES + [BLUESKY_CREATE_SCOPE]
        self.metadata = {'client_id': 'https://appview.craftsky.social/oauth-client-metadata.json', 'scope': ' '.join(self.advertised_scopes)}
        self.dns = {'Answer': [{'type': 16, 'data': '"did=' + module.DID + '"'}]}
        self.identity = {'id': module.DID, 'alsoKnownAs': ['at://craftsky.social'], 'service': [{'id': '#atproto_pds', 'serviceEndpoint': 'https://pds.example'}]}

    def verify(self, publication_only=False, release=None):
        def read(url):
            if 'plc.directory' in url:
                return copy.deepcopy(self.identity)
            if 'com.atproto.repo.getRecord' in url:
                return copy.deepcopy(self.record)
            return copy.deepcopy(self.metadata)
        with patch.object(module, 'read_json', side_effect=read), patch.object(module.urllib.request, 'urlopen', side_effect=lambda *_args, **_kwargs: io.BytesIO(json.dumps(self.dns).encode())):
            module.check('https://appview.craftsky.social', release=release, publication_only=publication_only)

    def test_current_publication_and_metadata_pass(self):
        self.verify()

    def test_unpublished_or_changed_permission_set_blocks(self):
        self.record['value']['defs']['main']['permissions'][0]['collection'].append('social.craftsky.extra.record')
        with self.assertRaisesRegex(ValueError, 'Published permission set'):
            self.verify(True)

    def test_wrong_authority_blocks(self):
        self.dns['Answer'][0]['data'] = '"did=did:plc:other"'
        with self.assertRaisesRegex(ValueError, 'DNS authority'):
            self.verify(True)

    def test_stale_production_scope_blocks_success(self):
        self.metadata['scope'] = 'atproto transition:generic'
        with self.assertRaisesRegex(ValueError, 'scopes'):
            self.verify()

    def test_missing_scope_and_duplicate_scope_block(self):
        for missing in self.advertised_scopes:
            with self.subTest(missing=missing):
                self.metadata['scope'] = ' '.join(scope for scope in self.advertised_scopes if scope != missing)
                with self.assertRaisesRegex(ValueError, 'scopes'):
                    self.verify()
        for extra in ['atproto', CHAT_SCOPES[0], 'rpc:chat.bsky.convo.sendMessage?aud=*',
                      'repo:app.bsky.feed.post?action=delete']:
            with self.subTest(extra=extra):
                self.metadata['scope'] = ' '.join(self.advertised_scopes + [extra])
                with self.assertRaisesRegex(ValueError, 'scopes'):
                    self.verify()

    def test_base_only_metadata_blocks(self):
        self.metadata['scope'] = self.scopes
        with self.assertRaisesRegex(ValueError, 'scopes'):
            self.verify()

    def test_reordered_metadata_passes(self):
        self.metadata['scope'] = ' '.join(reversed(self.advertised_scopes))
        self.verify()

    def test_optional_scopes_are_read_from_exact_release(self):
        original_source = module.source
        scope_path = 'appview/internal/auth/optional_chat_scopes.txt'
        tagged_scope = 'rpc:chat.bsky.convo.getMessages?aud=did:web:tagged.example%23bsky_chat'
        bluesky_scope_path = 'appview/internal/auth/scopes.go'
        tagged_bluesky_scope = 'repo:app.bsky.feed.post?action=update'
        self.metadata['scope'] = ' '.join([self.scopes, tagged_scope, tagged_bluesky_scope])

        def tagged_source(path, release):
            self.assertEqual(release, 'abc123')
            if path == scope_path:
                return tagged_scope
            if path == bluesky_scope_path:
                return f'const (\n    BlueskyPostCreateScope = "{tagged_bluesky_scope}"\n)'
            return original_source(path, None)

        with patch.object(module, 'source', side_effect=tagged_source) as read_source:
            self.verify(release='abc123')
            read_source.assert_any_call(scope_path, 'abc123')
            read_source.assert_any_call(bluesky_scope_path, 'abc123')

    def test_past_release_without_bluesky_consent_matches_its_metadata(self):
        original_source = module.source
        self.metadata['scope'] = ' '.join(self.scopes.split() + CHAT_SCOPES)

        def tagged_source(path, release):
            self.assertEqual(release, 'pre-feature')
            if path == 'appview/internal/auth/scopes.go':
                return 'package auth\n'
            return original_source(path, None)

        with patch.object(module, 'source', side_effect=tagged_source):
            self.verify(release='pre-feature')
            self.metadata['scope'] += ' ' + BLUESKY_CREATE_SCOPE
            with self.assertRaisesRegex(ValueError, 'scopes do not match'):
                self.verify(release='pre-feature')

    def test_wrong_client_id_blocks(self):
        self.metadata['client_id'] = 'https://appview.craftsky.social/oauth/client-metadata.json'
        with self.assertRaisesRegex(ValueError, 'client ID'):
            self.verify()

    def test_preflight_does_not_require_deployed_metadata(self):
        self.metadata = {}
        self.verify(True)

    def test_release_artifacts_are_read_from_exact_commit(self):
        with patch.object(module.subprocess, 'run') as run:
            run.return_value.stdout = 'tagged content'
            self.assertEqual(module.source('lexicon/social/craftsky/authFull.json', 'abc123'), 'tagged content')
            self.assertEqual(run.call_args.args[0], ['git', 'show', 'abc123:lexicon/social/craftsky/authFull.json'])


if __name__ == '__main__':
    unittest.main()
