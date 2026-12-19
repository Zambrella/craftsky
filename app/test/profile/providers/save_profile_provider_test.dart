import 'dart:async';

import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/business/data/business_repository.dart';
import 'package:craftsky_app/business/models/business_drafts.dart';
import 'package:craftsky_app/business/models/business_event.dart';
import 'package:craftsky_app/business/models/business_profile.dart';
import 'package:craftsky_app/business/providers/business_repository_provider.dart';
import 'package:craftsky_app/profile/data/profile_repository.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/profile/providers/profile_record_overlay.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/providers/save_profile_provider.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';
import 'package:craftsky_app/shared/mutations/pds_record_operation_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('IT-005 ordinary-only save sends no business request', () async {
    final profileRepository = _ProfileRepository();
    final businessRepository = _BusinessRepository();
    final container = ProviderContainer.test(
      overrides: [
        profileRepositoryProvider.overrideWithValue(profileRepository),
        businessRepositoryProvider.overrideWithValue(businessRepository),
      ],
    );
    final subscription = container.listen(saveProfileProvider, (_, _) {});
    addTearDown(subscription.close);
    await container.read(saveProfileProvider.future);

    final result = await container
        .read(saveProfileProvider.notifier)
        .save(
          currentProfile: _profile,
          displayName: 'Renamed',
          description: 'Bio',
          crafts: const ['sewing'],
        );

    expect(profileRepository.updateCalls, 1);
    expect(businessRepository.putCalls, 0);
    expect(result?.isFullSuccess, isTrue);
  });

  test('IT-005 business-only save sends complete declaration only', () async {
    final profileRepository = _ProfileRepository();
    final businessRepository = _BusinessRepository();
    final container = _container(profileRepository, businessRepository);
    final subscription = container.listen(saveProfileProvider, (_, _) {});
    addTearDown(subscription.close);
    await container.read(saveProfileProvider.future);
    final draft = BusinessDeclarationDraft.fromProfile(
      _businessProfile,
    ).copyWith(tagline: 'Updated');

    final result = await container
        .read(saveProfileProvider.notifier)
        .save(
          currentProfile: _profile.copyWith(
            accountType: AccountType.business,
            business: _businessProfile,
          ),
          ordinaryChanged: false,
          businessChanged: true,
          businessDraft: draft,
        );

    expect(profileRepository.updateCalls, 0);
    expect(businessRepository.putCalls, 1);
    expect(businessRepository.expectedCids, [_businessProfile.cid]);
    expect(businessRepository.bodies.single, isNot(contains('products')));
    expect(businessRepository.bodies.single['preserveProducts'], isTrue);
    expect(
      businessRepository.bodies.single['preserveUnknownCatalogValues'],
      isTrue,
    );
    expect(result?.isFullSuccess, isTrue);
    expect(
      container
          .read(pdsRecordOperationControllerProvider)
          .activeOverlays
          .single
          .optimisticValue,
      isA<BusinessProfile>().having(
        (profile) => profile.tagline,
        'tagline',
        'Updated',
      ),
    );
  });

  test('IT-005 partial save retries only the failed ordinary record', () async {
    final profileRepository = _ProfileRepository()
      ..updateError = Exception('ordinary failed');
    final businessRepository = _BusinessRepository();
    final container = _container(profileRepository, businessRepository);
    final subscription = container.listen(saveProfileProvider, (_, _) {});
    addTearDown(subscription.close);
    await container.read(saveProfileProvider.future);
    final current = _profile.copyWith(
      accountType: AccountType.business,
      business: _businessProfile,
    );
    final draft = BusinessDeclarationDraft.fromProfile(
      _businessProfile,
    ).copyWith(tagline: 'Updated');

    final partial = await container
        .read(saveProfileProvider.notifier)
        .save(
          currentProfile: current,
          businessChanged: true,
          businessDraft: draft,
          displayName: 'Renamed',
          description: 'Bio',
          crafts: const ['sewing'],
        );

    expect(partial?.retryOrdinary, isTrue);
    expect(partial?.retryBusiness, isFalse);
    expect(profileRepository.updateCalls, 1);
    expect(businessRepository.putCalls, 1);

    profileRepository.updateError = null;
    final retry = await container
        .read(saveProfileProvider.notifier)
        .save(
          currentProfile: current.copyWith(
            business: partial?.business.value as BusinessProfile?,
          ),
          ordinaryChanged: partial!.retryOrdinary,
          businessChanged: partial.retryBusiness,
          businessDraft: draft,
          displayName: 'Renamed',
          description: 'Bio',
          crafts: const ['sewing'],
        );

    expect(retry?.isFullSuccess, isTrue);
    expect(profileRepository.updateCalls, 2);
    expect(businessRepository.putCalls, 1);
  });

  test('IT-005 inverse partial save retries only business', () async {
    final profileRepository = _ProfileRepository();
    final businessRepository = _BusinessRepository()
      ..putError = Exception('business failed');
    final container = _container(profileRepository, businessRepository);
    final subscription = container.listen(saveProfileProvider, (_, _) {});
    addTearDown(subscription.close);
    await container.read(saveProfileProvider.future);
    final draft = BusinessDeclarationDraft.fromProfile(
      _businessProfile,
    ).copyWith(tagline: 'Updated');

    final partial = await container
        .read(saveProfileProvider.notifier)
        .save(
          currentProfile: _profile,
          businessChanged: true,
          businessDraft: draft,
          displayName: 'Renamed',
          crafts: const ['sewing'],
        );

    expect(partial?.retryOrdinary, isFalse);
    expect(partial?.retryBusiness, isTrue);
    businessRepository.putError = null;
    await container
        .read(saveProfileProvider.notifier)
        .save(
          currentProfile: partial?.ordinary.value as Profile?,
          ordinaryChanged: partial!.retryOrdinary,
          businessChanged: partial.retryBusiness,
          businessDraft: draft,
        );

    expect(profileRepository.updateCalls, 1);
    expect(businessRepository.putCalls, 2);
  });

  test('IT-016 profile editor retries business PUT with one key', () async {
    final businessRepository = _BusinessRepository()..ambiguousResponses = 1;
    final container = _container(_ProfileRepository(), businessRepository);
    final subscription = container.listen(saveProfileProvider, (_, _) {});
    addTearDown(subscription.close);
    await container.read(saveProfileProvider.future);

    final result = await container
        .read(saveProfileProvider.notifier)
        .save(
          currentProfile: _profile.copyWith(
            accountType: AccountType.business,
            business: _businessProfile,
          ),
          ordinaryChanged: false,
          businessChanged: true,
          businessDraft: BusinessDeclarationDraft.fromProfile(
            _businessProfile,
          ),
        );

    expect(result?.isFullSuccess, isTrue);
    expect(businessRepository.operationKeys, hasLength(2));
    expect(businessRepository.operationKeys.toSet(), hasLength(1));
    expect(
      isCanonicalPdsMutationOperationKey(
        businessRepository.operationKeys.first,
      ),
      isTrue,
    );
    expect(businessRepository.bodies[1], businessRepository.bodies[0]);
  });

  test(
    'IT-009 personal profile retries one immutable command '
    'and installs overlay',
    () async {
      final profileRepository = _ProfileRepository()..ambiguousResponses = 1;
      final container = _container(profileRepository, _BusinessRepository());
      final subscription = container.listen(saveProfileProvider, (_, _) {});
      addTearDown(subscription.close);
      await container.read(saveProfileProvider.future);

      final result = await container
          .read(saveProfileProvider.notifier)
          .save(
            currentProfile: _profile,
            displayName: 'Renamed',
            description: 'Bio',
            crafts: const ['quilting'],
          );

      expect(result?.ordinary.succeeded, isTrue);
      expect(profileRepository.operationKeys, hasLength(2));
      expect(profileRepository.operationKeys.toSet(), hasLength(1));
      expect(
        isCanonicalPdsMutationOperationKey(
          profileRepository.operationKeys.first,
        ),
        isTrue,
      );
      expect(
        container
            .read(pdsRecordOperationControllerProvider)
            .activeOverlays
            .single
            .optimisticValue,
        isA<AcceptedPersonalProfile>()
            .having(
              (value) => value.profile.displayName,
              'displayName',
              'Renamed',
            )
            .having((value) => value.profile.crafts, 'crafts', ['quilting']),
      );
    },
  );

  for (final replaceSession in [false, true]) {
    test(
      'both profile retries stop after '
      '${replaceSession ? 'session replacement' : 'account switch'}',
      () async {
        final profileRepository = _ProfileRepository()..ambiguousResponses = 1;
        final businessRepository = _BusinessRepository()
          ..ambiguousResponses = 1;
        final delaysEntered = Completer<void>();
        final resumeRetries = Completer<void>();
        var delayCount = 0;
        final controller = PdsRecordOperationController(schedule: (_, _) {});
        final storage = _RegistryStorage(
          SessionRegistry.empty().upsertAndActivate(
            token: 'alice-session',
            did: 'did:plc:alice',
            handle: 'alice.test',
          ),
        );
        final container = ProviderContainer.test(
          overrides: [
            secureSessionRegistryStorageProvider.overrideWithValue(storage),
            profileRepositoryProvider.overrideWithValue(profileRepository),
            businessRepositoryProvider.overrideWithValue(businessRepository),
            pdsMutationDelayProvider.overrideWithValue((_) {
              if (++delayCount == 2) delaysEntered.complete();
              return resumeRetries.future;
            }),
            pdsMutationJitterProvider.overrideWithValue((_) => 0),
            pdsRecordOperationControllerProvider.overrideWithValue(controller),
          ],
        );
        final subscription = container.listen(saveProfileProvider, (_, _) {});
        addTearDown(subscription.close);
        await container.read(sessionRegistryProvider.future);
        await container.read(saveProfileProvider.future);
        final pending = container
            .read(saveProfileProvider.notifier)
            .save(
              currentProfile: _profile,
              displayName: 'Renamed',
              businessChanged: true,
              businessDraft: BusinessDeclarationDraft.fromProfile(
                _businessProfile,
              ),
            );

        await delaysEntered.future;
        await container
            .read(sessionRegistryProvider.notifier)
            .upsertAndActivate(
              token: 'replacement-session',
              did: replaceSession ? 'did:plc:alice' : 'did:plc:bob',
              handle: replaceSession ? 'alice.test' : 'bob.test',
            );
        resumeRetries.complete();

        expect(await pending, isNull);
        expect(profileRepository.updateCalls, 1);
        expect(businessRepository.putCalls, 1);
        expect(controller.activeOverlays, isEmpty);
        expect(container.read(saveProfileProvider).isLoading, isTrue);
      },
    );
  }
}

ProviderContainer _container(
  _ProfileRepository profileRepository,
  _BusinessRepository businessRepository,
) => ProviderContainer.test(
  overrides: [
    profileRepositoryProvider.overrideWithValue(profileRepository),
    businessRepositoryProvider.overrideWithValue(businessRepository),
    pdsMutationDelayProvider.overrideWithValue((_) async {}),
    pdsMutationJitterProvider.overrideWithValue((_) => 0),
    pdsRecordOperationControllerProvider.overrideWithValue(
      PdsRecordOperationController(schedule: (_, _) {}),
    ),
  ],
);

final _profile = Profile(
  did: 'did:plc:alice',
  handle: 'alice.test',
  displayName: 'Alice',
  crafts: const ['sewing'],
);

final _businessProfile = BusinessProfile(
  cid: 'bafyreiaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  businessTypes: const [BusinessOpenValue(value: 'teacher', known: true)],
  products: const [
    BusinessProductView(title: 'Pattern', uri: 'https://example.com/pattern'),
  ],
);

final class _ProfileRepository extends Fake implements ProfileRepository {
  int updateCalls = 0;
  Exception? updateError;
  int ambiguousResponses = 0;
  final operationKeys = <String>[];

  @override
  Future<Profile> updateMe({
    required String operationKey,
    String? displayName,
    String? pronouns,
    String? description,
    List<String>? crafts,
    List<ProfileLink>? links,
    bool craftsOnly = false,
    bool? syncBluesky,
    String? blueskyCid,
    List<ProfileLink>? removedLinks,
    UploadedBlob? avatar,
    bool clearAvatar = false,
    UploadedBlob? banner,
    bool clearBanner = false,
  }) async {
    updateCalls++;
    operationKeys.add(operationKey);
    if (ambiguousResponses > 0) {
      ambiguousResponses--;
      throw const PdsMutationAmbiguousException(retryAfterSeconds: 1);
    }
    if (updateError case final error?) throw error;
    return _profile.copyWith(
      displayName: displayName,
      pronouns: pronouns,
      description: description,
      crafts: crafts,
    );
  }
}

final class _BusinessRepository extends Fake implements BusinessRepository {
  int putCalls = 0;
  Exception? putError;
  final bodies = <Map<String, dynamic>>[];
  final expectedCids = <Cid?>[];
  final operationKeys = <String>[];
  int ambiguousResponses = 0;

  @override
  Future<RecordMutationResult> putBusinessProfile(
    Map<String, dynamic> body, {
    required String operationKey,
    required Cid? expectedCid,
  }) async {
    putCalls++;
    bodies.add(body);
    expectedCids.add(expectedCid);
    operationKeys.add(operationKey);
    if (ambiguousResponses > 0) {
      ambiguousResponses--;
      throw const PdsMutationAmbiguousException(retryAfterSeconds: 1);
    }
    if (putError case final error?) throw error;
    return RecordMutationResult(
      cid: 'bafyreifbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    );
  }
}

final class _RegistryStorage implements SessionRegistryStorage {
  new(this.value);

  SessionRegistry value;

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}
