import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/feed/pages/post_thread_page.dart';
import 'package:craftsky_app/feed/providers/composer_image_state.dart';
import 'package:craftsky_app/feed/providers/composer_images_provider.dart';
import 'package:craftsky_app/feed/providers/post_comment_section_provider.dart';
import 'package:craftsky_app/feed/widgets/composer_image_attachment_section.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/notifications/models/notification_open_event.dart';
import 'package:craftsky_app/notifications/providers/notification_runtime_provider.dart';
import 'package:craftsky_app/profile/pages/profile_page.dart';
import 'package:craftsky_app/projects/widgets/project_composer_detail_page.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/service_status/data/announcement_dismissal_store.dart';
import 'package:craftsky_app/service_status/providers/service_status_controller.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/critical_journey_harness.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  configureCriticalJourneyPreferences();

  // IT-002 / FR-006, FR-008 / AC-009, AC-011; IT-001 real native socket corroboration.
  _criticalJourney(
    'status dismissal persists after actual preferences reload '
    'and fresh controller',
    (tester, harness) async {
      harness.status.document = {
        'schemaVersion': 2,
        'revision': 'A',
        'message': {
          'revision': 'A',
          'minVersion': '0.0.0',
          'title': 'Notice',
          'description': 'Public test notice',
        },
      };
      ProviderContainer fresh() => ProviderContainer(
        overrides: [
          statusMessageAudienceReadyProvider.overrideWithValue(true),
          serviceStatusRepositoryProvider.overrideWithValue(
            harness.status.repository,
          ),
        ],
      );
      final first = fresh();
      try {
        final controller = first.read(serviceStatusControllerProvider.notifier)
          ..start();
        await _pumpUntil(tester, () => controller.announcement != null);
        expect(await controller.dismissAnnouncement(), isTrue);
      } finally {
        first.dispose();
      }
      final preferences = await SharedPreferences.getInstance();
      await preferences.reload();
      expect(
        preferences.getString(PreferencesAnnouncementDismissalStore.key),
        'A',
      );
      final second = fresh();
      try {
        final restarted = second.read(serviceStatusControllerProvider.notifier)
          ..start();
        await _pumpUntil(
          tester,
          () =>
              second.read(serviceStatusControllerProvider).dismissalReady &&
              second.read(serviceStatusControllerProvider).document?.revision ==
                  'A',
        );
        expect(restarted.announcement, isNull);
        harness.status.document = {
          ...harness.status.document,
          'revision': 'unrelated',
        };
        await restarted.refresh();
        expect(restarted.announcement, isNull);
        harness.status.document = {
          ...harness.status.document,
          'revision': 'B',
          'message': {
            ...harness.status.document['message']! as Map<String, dynamic>,
            'revision': 'B',
          },
        };
        await restarted.refresh();
        expect(restarted.announcement?.revision, 'B');
        harness.status.document = {
          ...harness.status.document,
          'maintenance': {
            'title': 'Maintenance',
            'description': 'Public integration notice',
          },
        };
        await restarted.refresh();
        expect(restarted.maintenanceActive, isTrue);
        expect(harness.status.requests.length, greaterThanOrEqualTo(4));
        for (final headers in harness.status.requests) {
          expect(headers['authorization'], isNull);
          expect(headers['cookie'], isNull);
          expect(headers['x-device-id'], isNull);
        }
      } finally {
        second.dispose();
      }
    },
  );

  _criticalJourney(
    'authenticated read switches retained accounts and reloads account data',
    (tester, harness) async {
      final dependencies = await harness.loadPlatformDependencies();
      expect(dependencies.packageInfo.version, isNotEmpty);
      expect(dependencies.deviceInfo.platform, anyOf('Android', 'iOS'));

      await _mountApp(tester, harness);
      await _pumpUntilFound(tester, find.text('Alice timeline'));

      expect(
        harness.server.requests,
        contains(
          isA<RecordedRequest>()
              .having((request) => request.path, 'path', '/v1/feed/timeline')
              .having(
                (request) => request.authorization,
                'authorization',
                'Bearer alice-token',
              ),
        ),
      );

      await tester.longPress(
        find.byTooltip('Switch account').hitTestable().first,
      );
      await _pumpUntilFound(tester, find.text('Bob'));
      await tester.pumpAndSettle();
      expect(find.text('@bob.test'), findsOneWidget);
      await tester.tap(find.text('Bob'));
      await _pumpUntilFound(tester, find.text('Bob timeline'));

      expect(
        harness.container
            .read(sessionRegistryProvider)
            .requireValue
            .activeDid
            ?.value,
        'did:plc:bob',
      );
      expect(find.text('Alice timeline'), findsNothing);
      expect(
        harness.server.requests,
        contains(
          isA<RecordedRequest>()
              .having((request) => request.path, 'path', '/v1/feed/timeline')
              .having(
                (request) => request.authorization,
                'authorization',
                'Bearer bob-token',
              ),
        ),
      );
    },
  );

  // Edit posts IT-015 / FR-001, FR-004, FR-009 / AC-001, AC-008, AC-012, AC-024.
  _criticalJourney(
    'published edit saves, reports conflict and cancels over HTTP',
    (tester, harness) async {
      await harness.loadPlatformDependencies();
      await _mountApp(tester, harness);
      await _pumpUntilFound(tester, find.text('Alice timeline'));
      Future<void> openEdit() async {
        await tester.tap(
          find.byIcon(CraftskyIconsBold.more).hitTestable().first,
        );
        await _pumpUntilFound(tester, find.text('Edit').hitTestable());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit').hitTestable());
        await _pumpUntilFound(tester, find.byType(PostComposerSheet));
        await tester.pumpAndSettle();
      }

      await openEdit();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        'Alice timeline',
      );
      await tester.enterText(
        find.byType(EditableText).first,
        'Edited over HTTP',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _pumpUntilFound(
        tester,
        find.byKey(const Key('post-composer-primary-action')).hitTestable(),
      );
      await tester.tap(
        find.byKey(const Key('post-composer-primary-action')).hitTestable(),
      );
      await _pumpUntilAbsent(tester, find.byType(PostComposerSheet));
      await _pumpUntilFound(tester, find.text('Edited over HTTP'));
      expect(harness.server.editBodies, hasLength(1));
      final update = harness.server.requests.singleWhere(
        (r) => r.method == 'PATCH',
      );
      expect(update.path, '/v1/posts/did:plc:alice/alice-read');
      expect(update.authorization, 'Bearer alice-token');
      expect(update.expectedCid, 'bafyalice-read');
      expect(update.operationKey, isNotEmpty);
      expect(update.body!['changes'], containsPair('text', 'Edited over HTTP'));
      expect(harness.server.createBodies, isEmpty);

      harness.server.conflictNextEdit = true;
      await openEdit();
      await tester.enterText(
        find.byType(EditableText).first,
        'Recoverable input',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await _pumpUntilFound(
        tester,
        find.byKey(const Key('post-composer-primary-action')).hitTestable(),
      );
      await tester.tap(
        find.byKey(const Key('post-composer-primary-action')).hitTestable(),
      );
      await _pumpUntilFound(tester, find.textContaining('This post changed.'));
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        'Recoverable input',
      );
      await tester.tap(find.byType(CloseButton).hitTestable().first);
      await _pumpUntilFound(tester, find.text('Discard'));
      await tester.tap(find.text('Discard'));
      await _pumpUntilAbsent(tester, find.byType(PostComposerSheet));
      expect(
        harness.server.requests.where((r) => r.method == 'PATCH'),
        hasLength(2),
      );
      expect(harness.server.editBodies, hasLength(1));
      expect(harness.server.createBodies, isEmpty);
      expect(
        harness.server.requests.where(
          (r) =>
              r.method == 'POST' &&
              (r.path.contains('scheduled') || r.path.contains('draft')),
        ),
        isEmpty,
      );
    },
  );

  _criticalJourney(
    'composer publishes through the AppView client and updates the live feed',
    (tester, harness) async {
      await harness.loadPlatformDependencies();
      await _mountApp(tester, harness);
      await _pumpUntilFound(tester, find.text('Alice timeline'));

      await tester.tap(find.byIcon(CraftskyIconsBold.add).hitTestable().first);
      await _pumpUntilFound(tester, find.text('Regular post'));
      await tester.tap(find.text('Regular post'));
      await _pumpUntilFound(tester, find.byType(PostComposerSheet));

      await tester.enterText(
        find.byType(EditableText).first,
        'Integration write journey',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      // REG-003 / FR-009, RULE-004 / AC-008, AC-012: accepted HTTP write continues under cover.
      final finishWrite = Completer<void>();
      harness.server.createGate = finishWrite.future;
      addTearDown(() {
        if (!finishWrite.isCompleted) finishWrite.complete();
      });
      await _pumpUntilFound(
        tester,
        find.byKey(const Key('post-composer-primary-action')).hitTestable(),
      );
      await tester.tap(
        find.byKey(const Key('post-composer-primary-action')).hitTestable(),
      );
      await _pumpUntil(
        tester,
        () => harness.server.requests.any(
          (request) => request.method == 'POST' && request.path == '/v1/posts',
        ),
      );
      harness.status.document = {
        'schemaVersion': 2,
        'maintenance': {
          'title': 'Maintenance',
          'description': 'Public integration notice',
        },
        'revision': 'maintenance-A',
      };
      await harness.container
          .read(serviceStatusControllerProvider.notifier)
          .refresh();
      await tester.pump();
      expect(find.text('Maintenance'), findsOneWidget);
      expect(harness.server.createBodies, isEmpty);
      finishWrite.complete();
      await _pumpUntil(
        tester,
        () => harness.server.createBodies.isNotEmpty,
      );
      await _pumpUntilAbsent(tester, find.byType(PostComposerSheet));
      expect(find.text('Maintenance'), findsOneWidget);
      harness.status.document = {
        'schemaVersion': 2,
        'revision': 'normal-B',
      };
      await harness.container
          .read(serviceStatusControllerProvider.notifier)
          .refresh();
      await _pumpUntilAbsent(tester, find.text('Maintenance'));
      await _pumpUntilFound(tester, find.text('Integration write journey'));

      expect(harness.server.createBodies, hasLength(1));
      expect(
        harness.server.createBodies.single['text'],
        'Integration write journey',
      );
      expect(harness.server.createBodies.single['langs'], ['en']);
      expect(
        harness.server.requests,
        contains(
          isA<RecordedRequest>()
              .having((request) => request.method, 'method', 'POST')
              .having((request) => request.path, 'path', '/v1/posts')
              .having(
                (request) => request.authorization,
                'authorization',
                'Bearer alice-token',
              ),
        ),
      );
    },
  );

  _criticalJourney(
    'notification open traverses the runtime and pushes a profile deep link',
    (tester, harness) async {
      await harness.loadPlatformDependencies();
      await _mountApp(tester, harness);
      await _pumpUntilFound(tester, find.text('Alice timeline'));
      expect(harness.notificationService.initialized, isTrue);
      final runtime = harness.container.read(notificationRuntimeProvider);
      await runtime.start();
      await runtime.updateReadiness(
        did: AccountKey('did:plc:alice').did,
        onboarded: true,
      );
      await runtime.receiveOpen(
        NotificationOpenAttempt.fromProviderData({
          'payloadVersion': '1',
          'type': 'follow',
          'accountSubscriptionId': 'integration-alice-binding',
          'actorDid': 'did:plc:notified',
        }),
      );

      await _pumpUntilFound(tester, find.byType(ProfilePage));
      await _pumpUntilFound(tester, find.text('Notified Maker'));
      expect(
        harness.container.read(goRouterProvider).state.uri.path,
        '/profiles/did%3Aplc%3Anotified',
      );
      expect(
        harness.container.read(sessionRegistryProvider).requireValue.activeDid,
        AccountKey('did:plc:alice').did,
      );
    },
  );

  _criticalJourney('named project link publishes an exact AppView link facet', (
    tester,
    harness,
  ) async {
    await harness.loadPlatformDependencies();
    await _mountApp(tester, harness);
    await _pumpUntilFound(tester, find.text('Alice timeline'));
    await tester.tap(find.byIcon(CraftskyIconsBold.add).hitTestable().first);
    await _pumpUntilFound(tester, find.text('Regular post'));
    await tester.tap(find.text('Regular post'));
    await _pumpUntilFound(tester, find.byType(PostComposerSheet));
    await tester.enterText(find.byType(EditableText).first, '🧶 Made !sock');
    await _pumpUntilFound(tester, find.text('Birch socks'));
    await tester.tap(find.text('Birch socks').hitTestable().first);
    await tester.pump();
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .text,
      '🧶 Made Birch socks ',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('post-composer-primary-action')).hitTestable(),
    );
    await _pumpUntil(tester, () => harness.server.createBodies.isNotEmpty);
    final post = harness.server.createBodies.single;
    final facets = post['facets']! as List<dynamic>;
    expect(facets, [
      {
        'index': {'byteStart': 10, 'byteEnd': 21},
        'features': [
          {
            r'$type': 'app.bsky.richtext.facet#link',
            'uri':
                'https://app.craftsky.social/posts/did:plc:alice/socks-update',
          },
        ],
      },
    ]);
    expect(
      harness.server.requests
          .where(
            (request) => request.path == '/v1/profiles/me/project-suggestions',
          )
          .single
          .authorization,
      'Bearer alice-token',
    );
  });

  for (final shareToBluesky in [false, true]) {
    _criticalJourney(
      'project update prefills details and publishes its source'
      '${shareToBluesky ? ' with a Bluesky share' : ''}',
      (tester, harness) async {
        await harness.loadPlatformDependencies();
        await _mountApp(tester, harness);
        await _pumpUntilFound(tester, find.text('Alice timeline'));
        await tester.tap(
          find.byIcon(CraftskyIconsBold.add).hitTestable().first,
        );
        await _pumpUntilFound(tester, find.text('Project update'));
        await tester.tap(find.text('Project update'));
        await _pumpUntilFound(tester, find.text('Birch socks'));
        await tester.tap(find.text('Birch socks').hitTestable().first);
        await _pumpUntilFound(tester, find.byType(ProjectComposerSheet));
        final title = find.byKey(const Key('project-title-input'));
        expect(tester.widget<TextField>(title).controller!.text, 'Birch socks');
        final images = tester.widget<ComposerImageAttachmentSection>(
          find.byType(ComposerImageAttachmentSection),
        );
        expect(images.imagesState.images, isEmpty);
        final body = find.descendant(
          of: find.byKey(const Key('project-composer-body-editor')),
          matching: find.byType(TextField),
        );
        expect(tester.widget<TextField>(body).controller!.text, isEmpty);
        await tester.ensureVisible(body);
        await tester.enterText(body, 'I finished the heel.');
        FocusManager.instance.primaryFocus?.unfocus();
        if (shareToBluesky) {
          await tester.pumpAndSettle();
          final share = find.byKey(const Key('composer-bluesky-control'));
          await tester.ensureVisible(share);
          await _pumpUntilFound(tester, share.hitTestable());
          await tester.tap(share.hitTestable());
          final caption = find.byKey(const Key('project-bluesky-caption'));
          await _pumpUntilFound(tester, caption);
          final route = ModalRoute.of(tester.element(caption));
          expect(
            route,
            isA<MaterialPageRoute<Object?>>().having(
              (route) => route.fullscreenDialog,
              'fullscreenDialog',
              isFalse,
            ),
          );
          expect(
            find.ancestor(
              of: caption,
              matching: find.byType(ProjectComposerDetailPage),
            ),
            findsOneWidget,
          );
          expect(
            find.ancestor(of: caption, matching: find.byType(BrandTextField)),
            findsOneWidget,
          );
          await tester.pumpAndSettle();
          await tester.pageBack();
          await _pumpUntilAbsent(tester, caption);
          await _pumpUntilFound(tester, share.hitTestable());
          expect(
            tester.widget<TextField>(body).controller!.text,
            'I finished the heel.',
          );
          await tester.tap(share.hitTestable());
          await _pumpUntilFound(tester, caption);
          expect(
            tester.widget<TextField>(caption).controller!.text,
            'I finished the heel.',
          );
          expect(find.text('Project card preview'), findsOneWidget);
          await tester.enterText(caption, '  🧶 @bob');
          final mention = find.text('Bob the knitter').hitTestable();
          await _pumpUntilFound(tester, mention);
          await tester.tap(mention);
          expect(
            tester.widget<TextField>(caption).controller!.text,
            '  🧶 @bob.test ',
          );
          await tester.enterText(caption, '  🧶 @bob.test #sock');
          final hashtag = find.text('#SockKnitting').hitTestable();
          await _pumpUntilFound(tester, hashtag);
          await tester.tap(hashtag);
          expect(
            tester.widget<TextField>(caption).controller!.text,
            '  🧶 @bob.test #SockKnitting ',
          );
          await tester.pumpAndSettle();
          final keyboardDone = find.byKey(const Key('form-keyboard-done'));
          if (keyboardDone.hitTestable().evaluate().isNotEmpty) {
            await tester.tap(keyboardDone.hitTestable());
          }
          final confirm = find.byKey(const Key('project-bluesky-confirm'));
          await _pumpUntilFound(tester, confirm.hitTestable());
          await tester.tap(confirm.hitTestable());
          await _pumpUntil(tester, () => caption.evaluate().isEmpty);
          expect(harness.server.createBodies, isEmpty);
        }
        // Seed the uploaded photo at the PDS fixture boundary and exercise the
        // real post write.
        final provider = images.imagesProvider! as ComposerImagesProvider;
        harness.container.read(provider.notifier).seedScheduledImages(const [
          ComposerImageDraft(
            id: 'new-photo',
            fileName: 'heel.jpg',
            mimeType: 'image/jpeg',
            altText: 'The sock heel',
            phase: ImageUploaded(
              UploadedDraftImage(
                cid: 'bafy-new-photo',
                mime: 'image/jpeg',
                size: 100,
              ),
            ),
          ),
        ]);
        await tester.pumpAndSettle();
        final publish = find.byKey(
          const Key('project-composer-primary-action'),
        );
        await tester.tap(publish.hitTestable());
        await _pumpUntil(tester, () => harness.server.createBodies.isNotEmpty);
        final post = harness.server.createBodies.single;
        expect(post['text'], 'I finished the heel.');
        expect(post['project'], {
          'common': {
            'title': 'Birch socks',
            'craftType': 'social.craftsky.feed.defs#knitting',
            'status': 'social.craftsky.feed.defs#finished',
          },
        });
        expect(post['projectUpdateSource'], {
          'makeUri': 'at://did:plc:alice/social.craftsky.feed.post/socks-root',
          'previousUri':
              'at://did:plc:alice/social.craftsky.feed.post/socks-update',
        });
        if (shareToBluesky) {
          expect(post['blueskyCrossPost'], {
            'text': '🧶 @bob.test #SockKnitting',
            'facets': [
              {
                'index': {'byteStart': 5, 'byteEnd': 14},
                'features': [
                  {
                    r'$type': 'app.bsky.richtext.facet#mention',
                    'did': 'did:plc:bob',
                  },
                ],
              },
              {
                'index': {'byteStart': 15, 'byteEnd': 28},
                'features': [
                  {
                    r'$type': 'app.bsky.richtext.facet#tag',
                    'tag': 'SockKnitting',
                  },
                ],
              },
            ],
          });
          await _pumpUntilFound(
            tester,
            find.text('Posted to CraftSky and Bluesky.'),
          );
          final detail = find.byType(PostThreadPage);
          await _pumpUntilFound(tester, detail);
          expect(
            tester.widget<PostThreadPage>(detail).rkey.value,
            'alice-created',
          );
          await _pumpUntilFound(
            tester,
            find.descendant(of: detail, matching: find.text('Birch socks')),
          );
          harness.server.sharedProjectIndexed = true;
          harness.container.invalidate(postCommentSectionProvider);
          await _pumpUntilFound(tester, find.text('Indexed Birch socks'));
        } else {
          expect(post, isNot(contains('blueskyCrossPost')));
        }
      },
    );
  }
}

// Keep socket creation, provider disposal, and awaited server shutdown inside
// testWidgets' guarded zone. A package-level setUp/addTearDown can otherwise
// deliver connection cancellation into a test that has already completed.
void _criticalJourney(
  String description,
  Future<void> Function(WidgetTester, CriticalJourneyHarness) body,
) {
  testWidgets(description, (tester) async {
    final harness = await CriticalJourneyHarness.start();
    try {
      await body(tester, harness);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await harness.close();
      tester.view.reset();
    }
  });
}

Future<void> _mountApp(
  WidgetTester tester,
  CriticalJourneyHarness harness,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // Keep native keyboard insets and the logical viewport in the same scale.
  tester.view.physicalSize =
      const Size(402, 874) * tester.view.devicePixelRatio;
  await tester.pumpWidget(harness.app);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(condition(), isTrue);
}

Future<void> _pumpUntilAbsent(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
}) => _pumpUntil(tester, () => finder.evaluate().isEmpty, timeout: timeout);

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsWidgets);
}
