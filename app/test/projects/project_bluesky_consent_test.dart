import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/projects/providers/project_bluesky_consent_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const attemptId = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
  const staleAttempt = 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBA';
  final alice = AccountKey('did:plc:alice');
  final source = _lease(alice, 1, 1);
  final confirmed = _lease(alice, 2, 2);

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'AT-005 restores the exact local draft revision after restart',
    () async {
      final initiating = ProviderContainer();
      await initiating
          .read(projectBlueskyConsentProvider.notifier)
          .begin(
            draftId: 'project-draft',
            revision: 2,
            source: source,
            attemptId: attemptId,
          );
      initiating.dispose();

      final returned = ProviderContainer();
      addTearDown(returned.dispose);
      final consent = returned.read(projectBlueskyConsentProvider.notifier);
      await consent.finish(
        attemptId: attemptId,
        source: source,
        current: confirmed,
        authorized: true,
      );
      final result = returned.read(projectBlueskyConsentProvider)!;
      expect(result.draftId, 'project-draft');
      expect(result.revision, 2);
      expect(result.lease, confirmed);
      expect(result.authorized, isTrue);
      expect('$result', isNot(contains('project-draft')));
      consent.clearReturn();
      await consent.finish(
        attemptId: attemptId,
        source: source,
        current: confirmed,
        authorized: true,
      );
      expect(returned.read(projectBlueskyConsentProvider), isNull);
    },
  );

  test(
    'AT-005 returns declined consent only to the initiating activation',
    () async {
      final returned = ProviderContainer();
      addTearDown(returned.dispose);
      final consent = returned.read(projectBlueskyConsentProvider.notifier);
      await consent.begin(
        draftId: 'project-draft',
        revision: 1,
        source: source,
        attemptId: attemptId,
      );

      final differentActivation = _lease(alice, 1, 3);
      await consent.finish(
        attemptId: attemptId,
        source: differentActivation,
        current: differentActivation,
        authorized: false,
      );
      expect(returned.read(projectBlueskyConsentProvider), isNull);

      final other = _lease(AccountKey('did:plc:bob'), 3, 4);
      await consent.finish(
        attemptId: attemptId,
        source: source,
        current: other,
        authorized: true,
      );
      expect(returned.read(projectBlueskyConsentProvider), isNull);

      await consent.finish(
        attemptId: attemptId,
        source: source,
        current: source,
        authorized: false,
      );
      expect(returned.read(projectBlueskyConsentProvider)?.authorized, isFalse);
    },
  );

  test(
    'stale callbacks and unrelated drafts preserve the new attempt',
    () async {
      final container = ProviderContainer.test();
      final consent = container.read(projectBlueskyConsentProvider.notifier);
      await consent.begin(
        draftId: 'older-project',
        revision: 1,
        source: source,
        attemptId: staleAttempt,
      );
      await consent.begin(
        draftId: 'matching-project',
        revision: 3,
        source: source,
        attemptId: attemptId,
      );
      await consent.abandon(source, draftId: 'older-project');
      for (final authorized in [false, true]) {
        await consent.finish(
          attemptId: staleAttempt,
          source: source,
          current: authorized ? confirmed : source,
          authorized: authorized,
        );
        expect(container.read(projectBlueskyConsentProvider), isNull);
      }
      await consent.finish(
        attemptId: attemptId,
        source: source,
        current: confirmed,
        authorized: true,
      );
      expect(
        container.read(projectBlueskyConsentProvider)?.draftId,
        'matching-project',
      );
    },
  );
}

ActiveAccountLease _lease(AccountKey account, int session, int activation) =>
    ActiveAccountLease(
      session: AccountSessionLease(
        account: account,
        sessionGeneration: session,
      ),
      activationGeneration: activation,
    );
