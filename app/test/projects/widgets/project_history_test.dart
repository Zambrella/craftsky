import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/widgets/project_history.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_support/post_fixtures.dart';

void main() {
  testWidgets('IT-008 reloads history after a continuation is rejected', (
    tester,
  ) async {
    final cursors = <String?>[];
    await _openHistory(tester, (options, handler) {
      final cursor = options.queryParameters['cursor'] as String?;
      cursors.add(cursor);
      if (cursor != null) {
        handler.reject(
          DioException(
            requestOptions: options,
            error: const ApiBadRequest('invalid_cursor'),
          ),
        );
        return;
      }
      final firstPage = cursors.length == 1;
      handler.resolve(
        Response<Map<String, dynamic>>(
          requestOptions: options,
          data: {
            'items': [
              {
                'kind': 'projectUpdate',
                'post': postWirePayload(text: 'Current project update'),
              },
              {
                'kind': 'projectUpdate',
                'post': postWirePayload(
                  rkey: firstPage ? 'old-page' : 'new-page',
                  text: firstPage ? 'Old page' : 'New first page',
                ),
              },
            ],
            'cursor': firstPage ? 'expired' : null,
          },
        ),
      );
    });
    expect(find.text('Old page'), findsOneWidget);
    expect(find.text('Current project update'), findsNothing);
    await tester.tap(find.text('Load more posts'));
    await tester.pumpAndSettle();
    expect(cursors, [null, 'expired', null]);
    expect(find.text('Old page'), findsNothing);
    expect(find.text('New first page'), findsOneWidget);
  });

  testWidgets('IT-018 history presents the warning before warned content', (
    tester,
  ) async {
    await _openHistory(tester, (options, handler) {
      handler.resolve(
        Response<Map<String, dynamic>>(
          requestOptions: options,
          data: {
            'items': [
              {
                'kind': 'linkedPost',
                'post': {
                  ...postWirePayload(
                    rkey: 'linked',
                    text: 'Warned caption canary',
                  ),
                  'moderation': {'warningKind': 'post'},
                },
              },
              {
                'kind': 'projectUpdate',
                'post': postWirePayload(rkey: 'other', text: 'Visible caption'),
              },
            ],
          },
        ),
      );
    });
    expect(find.text('Warned caption canary'), findsNothing);
    expect(
      find.text('This post may not follow CraftSky community guidelines.'),
      findsOneWidget,
    );
    expect(find.text('Visible caption'), findsOneWidget);
  });

  testWidgets('history with only the current update shows an empty message', (
    tester,
  ) async {
    await _openHistory(tester, (options, handler) {
      handler.resolve(
        Response<Map<String, dynamic>>(
          requestOptions: options,
          data: {
            'items': [
              {
                'kind': 'projectUpdate',
                'post': postWirePayload(text: 'Current project update'),
              },
            ],
          },
        ),
      );
    });
    expect(find.text('Current project update'), findsNothing);
    expect(
      find.text('There are no other posts about this project.'),
      findsOneWidget,
    );
  });
}

Future<void> _openHistory(
  WidgetTester tester,
  void Function(RequestOptions, RequestInterceptorHandler) respond,
) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
  addTearDown(dio.close);
  dio.interceptors.add(InterceptorsWrapper(onRequest: respond));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        browsingContextProvider.overrideWith(_HistoryBrowsingContext.new),
        projectRelationshipsApiProvider.overrideWithValue(
          ProjectRelationshipsApi(dio),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ProjectHistoryActions(
            post: postFixture().copyWith(
              projectNavigation: {'hasHistory': true},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('All posts about this project'));
  await tester.pumpAndSettle();
}

class _HistoryBrowsingContext extends BrowsingContextNotifier {
  @override
  BrowsingContext build() => const GuestBrowsingContext(epoch: 1);
}
