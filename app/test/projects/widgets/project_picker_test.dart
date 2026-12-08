import 'dart:async';

import 'package:craftsky_app/auth/models/session_registry.dart' as model;
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/widgets/compact_profile_identity.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/widgets/project_picker.dart';
import 'package:craftsky_app/router/responsive_modal_navigation.dart';
import 'package:craftsky_app/shared/time/relative_time_text.dart';
import 'package:craftsky_app/shared/widgets/post_summary.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_support/post_fixtures.dart';

void main() {
  testWidgets('fullscreen picker shows progress on the selected project', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844)
      ..padding = const FakeViewPadding(top: 59, bottom: 34);
    addTearDown(tester.view.reset);
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
    addTearDown(dio.close);
    final requests = <Uri>[];
    final selections = <(RequestOptions, RequestInterceptorHandler)>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options.uri);
          if (options.path.endsWith('/project-update-source')) {
            selections.add((options, handler));
            return;
          }
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              data: {
                'items': [
                  {
                    'postRef': {
                      'uri': 'at://did:plc:alice/social.craftsky.feed.post/hat',
                      'did': 'did:plc:alice',
                      'rkey': 'hat',
                    },
                    'makeUri':
                        'at://did:plc:alice/social.craftsky.feed.post/hat',
                    'displayName': 'Knitting project · 4 May',
                    'post': postWirePayload(
                      rkey: 'hat',
                      text: 'I finished the crown.',
                    ),
                  },
                ],
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionRegistryProvider.overrideWith(_Registry.new),
          projectRelationshipsApiProvider.overrideWithValue(
            ProjectRelationshipsApi(dio),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => unawaited(showProjectUpdatePicker(context)),
                child: const Text('Open picker'),
              ),
            ),
          ),
        ),
      ),
    );
    final trigger = find.text('Open picker');
    ProviderScope.containerOf(
      tester.element(trigger),
      listen: false,
    ).read(sessionRegistryProvider);
    await tester.pump();
    await tester.tap(trigger);
    await tester.pumpAndSettle();

    final input = find.byType(BrandTextField);
    final appBar = find.byType(AppBar);
    final result = find.byType(PostSummary);
    final close = find.byType(CloseButton);
    expect(
      ModalRoute.of(tester.element(input)),
      isA<FullscreenModalRoute<ProjectUpdateSeed>>(),
    );
    expect(find.widgetWithText(AppBar, 'Project update'), findsOneWidget);
    expect(
      tester.getRect(input).top - tester.getRect(appBar).bottom,
      inInclusiveRange(0, 16),
    );
    expect(find.text('Knitting project · 4 May'), findsOneWidget);
    expect(find.text('I finished the crown.'), findsOneWidget);
    expect(find.byType(CompactProfileIdentity), findsNothing);
    expect(find.byType(ProfileAvatar), findsNothing);
    expect(find.byType(RelativeTimeText), findsOneWidget);
    expect(
      tester.getRect(result).top - tester.getRect(input).bottom,
      inInclusiveRange(0, 16),
    );

    expect(tester.testTextInput.isVisible, isFalse);
    await tester.enterText(find.byType(TextField), '  Knitting  ');
    tester.view.viewInsets = const FakeViewPadding(bottom: 310);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(requests.map((uri) => uri.path), [
      '/v1/profiles/me/project-suggestions',
      '/v1/profiles/me/project-suggestions',
    ]);
    expect(requests.map((uri) => uri.queryParameters['includePost']), [
      'true',
      'true',
    ]);
    expect(requests.map((uri) => uri.queryParameters['q']), ['', 'Knitting']);
    expect(result.hitTestable(), findsOneWidget);
    expect(close.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Knitting project · 4 May'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    final spinner = find.byType(StitchProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(find.descendant(of: result, matching: spinner), findsOneWidget);
    expect(find.byType(CraftskyDialog), findsNothing);
    expect(tester.widget<BrandTextField>(input).enabled, isFalse);
    expect(tester.widget<PostSummary>(result).onTap, isNull);
    expect(selections, hasLength(1));
    expect(
      selections.single.$1.path,
      '/v1/posts/did:plc:alice/hat/project-update-source',
    );

    final (failedRequest, failedHandler) = selections.single;
    failedHandler.reject(
      DioException(
        requestOptions: failedRequest,
        type: DioExceptionType.connectionError,
      ),
    );
    await tester.pumpAndSettle();
    expect(spinner, findsNothing);
    expect(tester.widget<BrandTextField>(input).enabled, isTrue);
    final retry = find.widgetWithText(TextButton, 'Retry');
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(spinner, findsOneWidget);
    expect(selections, hasLength(2));

    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(selections.last.$1.cancelToken?.isCancelled, isTrue);
    expect(input, findsNothing);
    expect(trigger.hitTestable(), findsOneWidget);
  });
}

class _Registry extends SessionRegistry {
  @override
  Future<model.SessionRegistry> build() async =>
      model.SessionRegistry.empty().upsertAndActivate(
        token: 'test',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
}
