import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/widgets/project_history.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_support/post_fixtures.dart';

void main() {
  testWidgets('shows three posts on each side and pages outward', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <(String, String?)>[];
    final controller = await _openTimeline(tester, (options, handler) {
      final direction = options.queryParameters['direction']! as String;
      final cursor = options.queryParameters['cursor'] as String?;
      requests.add((direction, cursor));
      expect(options.path, '/v1/posts/did:plc:alice/3lf2abc/project-history');
      expect(options.queryParameters['limit'], 3);
      _respond(
        options,
        handler,
        [
          if (cursor == null) ...[
            _entry('3lf2abc', 'Duplicate viewed project'),
            for (var i = 1; i <= 3; i++)
              _entry('$direction-$i', '$direction $i'),
          ] else ...[
            for (var i = 4; i <= 6; i++)
              _entry('$direction-$i', '$direction $i'),
          ],
        ],
        cursor: cursor == null ? 'next-$direction' : null,
      );
    });

    final main = find.text('Current project update');
    final newer = find.text('newer 1');
    final older = find.text('older 1');
    expect(requests, containsAll([('newer', null), ('older', null)]));
    expect(find.text('Duplicate viewed project'), findsNothing);
    expect(find.text('Viewing this update'), findsNothing);
    expect(find.text('Newer posts'), findsNothing);
    expect(find.text('Older posts'), findsNothing);
    expect(find.bySemanticsLabel('Newer posts'), findsOneWidget);
    expect(find.bySemanticsLabel('Older posts'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^newer [1-3]$')), findsNWidgets(3));
    expect(find.textContaining(RegExp(r'^older [1-3]$')), findsNWidgets(3));
    expect(tester.getTopLeft(newer).dy, lessThan(tester.getTopLeft(main).dy));
    expect(tester.getTopLeft(main).dy, lessThan(tester.getTopLeft(older).dy));
    expect(tester.getTopLeft(main).dx, 16);
    expect(tester.getTopLeft(newer).dx, 44);
    expect(tester.getTopLeft(older).dx, 44);

    final priorTop = tester.getTopLeft(main).dy;
    await tester.tap(find.text('Load newer posts'));
    await tester.pumpAndSettle();
    expect(requests.last, ('newer', 'next-newer'));
    expect(find.text('Load older posts'), findsOneWidget);
    expect(tester.getTopLeft(main).dy, closeTo(priorTop, 1));
    expect(
      tester.getTopLeft(find.text('newer 4')).dy,
      lessThan(tester.getTopLeft(newer).dy),
    );

    final loadOlder = find.text('Load older posts');
    await _bringIntoView(tester, controller, loadOlder);
    await tester.tap(loadOlder);
    await tester.pumpAndSettle();
    expect(requests.last, ('older', 'next-older'));
    expect(
      tester.getTopLeft(find.text('older 4')).dy,
      greaterThan(tester.getTopLeft(older).dy),
    );
    expect(find.text('Load newer posts'), findsNothing);
    expect(find.text('Load older posts'), findsNothing);

    final linkedPost = find.text('older 5');
    await _bringIntoView(tester, controller, linkedPost);
    await tester.tap(linkedPost);
    await tester.pumpAndSettle();
    expect(find.text('Opened did:plc:alice/older-5'), findsOneWidget);
  });

  testWidgets(
    'shows project status above captions and caps linked text at two lines',
    (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(560, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const caption = 'Added the collar and finished the last few seams.';
      const linkedText =
          'This is the regular post that links to the project. '
          'It has enough text to use a second line and then be truncated.';
      await _openTimeline(tester, (options, handler) {
        _respond(options, handler, [
          if (options.queryParameters['direction'] == 'newer') ...[
            _projectEntry(
              'finished',
              caption,
              'social.craftsky.feed.defs#finished',
            ),
            _projectEntry('wip', 'Working on the sleeves.', 'wip'),
            _projectEntry('unknown', '', 'unknown'),
          ] else
            _entry('linked', linkedText),
        ]);
      });

      final finishedCaption = find.text(caption);
      final linkedCaption = find.text(linkedText);
      final projectUpdate = find.text('Project update').first;
      expect(find.text('Project update'), findsNWidgets(3));
      expect(find.text('Finished'), findsOneWidget);
      expect(find.text('WIP'), findsOneWidget);
      expect(find.text('Linked post'), findsOneWidget);
      expect(find.text('Project title canary'), findsNothing);
      expect(find.text('unknown'), findsNothing);
      expect(
        tester.getTopRight(projectUpdate).dx,
        lessThan(tester.getTopLeft(find.text('Finished')).dx),
      );
      expect(
        tester.getBottomLeft(projectUpdate).dy,
        lessThanOrEqualTo(tester.getTopLeft(finishedCaption).dy),
      );
      expect(
        tester.getBottomLeft(find.text('Linked post')).dy,
        lessThanOrEqualTo(tester.getTopLeft(linkedCaption).dy),
      );
      expect(tester.widget<Text>(finishedCaption).maxLines, 1);
      expect(tester.widget<Text>(linkedCaption).maxLines, 2);
      expect(
        tester.getSize(linkedCaption).height,
        closeTo(tester.getSize(finishedCaption).height * 2, 1),
      );
    },
  );

  testWidgets('late initial history preserves the comments scroll position', (
    tester,
  ) async {
    final pending = <String, (RequestOptions, RequestInterceptorHandler)>{};
    final controller = await _openTimeline(tester, (options, handler) {
      pending[options.queryParameters['direction']! as String] = (
        options,
        handler,
      );
    }, settle: false);
    final comments = find.text('Comments');
    controller.jumpTo(tester.getTopLeft(comments).dy);
    await tester.pump();
    final top = tester.getTopLeft(comments).dy;

    for (final direction in ['older', 'newer']) {
      final (options, handler) = pending[direction]!;
      _respond(options, handler, [
        _entry('$direction-1', '$direction 1'),
        _entry('$direction-2', '$direction 2'),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getTopLeft(comments).dy, closeTo(top, 1));
    }
  });

  testWidgets('restarts only the side whose cursor expired', (tester) async {
    final requests = <(String, String?)>[];
    await _openTimeline(tester, (options, handler) {
      final direction = options.queryParameters['direction']! as String;
      final cursor = options.queryParameters['cursor'] as String?;
      requests.add((direction, cursor));
      if (direction == 'older') {
        _respond(options, handler, [_entry('older', 'Other side')]);
      } else if (cursor != null) {
        handler.reject(
          DioException(
            requestOptions: options,
            error: const ApiBadRequest('invalid_cursor'),
          ),
        );
      } else {
        final restarted = requests.contains(('newer', 'expired'));
        _respond(
          options,
          handler,
          [_entry('newer', restarted ? 'Refreshed window' : 'Stale window')],
          cursor: restarted ? null : 'expired',
        );
      }
    });

    expect(find.text('Stale window'), findsOneWidget);
    await tester.tap(find.text('Load newer posts'));
    await tester.pumpAndSettle();
    expect(requests.where((request) => request.$1 == 'newer'), [
      ('newer', null),
      ('newer', 'expired'),
      ('newer', null),
    ]);
    expect(requests.where((request) => request.$1 == 'older'), [
      ('older', null),
    ]);
    expect(find.text('Stale window'), findsNothing);
    expect(find.text('Refreshed window'), findsOneWidget);
    expect(find.text('Other side'), findsOneWidget);
  });

  testWidgets('warned timeline rows hide their status, title and caption', (
    tester,
  ) async {
    await _openTimeline(tester, (options, handler) {
      _respond(options, handler, [
        if (options.queryParameters['direction'] == 'older') ...[
          {
            'kind': 'projectUpdate',
            'post': {
              ...postWirePayload(rkey: 'warned', text: 'Warned caption canary'),
              'project': {
                'common': {
                  'craftType': 'knitting',
                  'status': 'finished',
                  'title': 'Warned title canary',
                },
              },
              'moderation': {'warningKind': 'post'},
            },
          },
          _entry('other', 'Visible linked post'),
        ],
      ]);
    });
    expect(find.text('Content warning'), findsOneWidget);
    expect(find.text('Finished'), findsNothing);
    expect(find.text('Warned caption canary'), findsNothing);
    expect(find.text('Warned title canary'), findsNothing);
    expect(find.text('Visible linked post'), findsOneWidget);
  });

  testWidgets('keeps the main card alone if both sides are empty', (
    tester,
  ) async {
    await _openTimeline(tester, (options, handler) {
      _respond(options, handler, []);
    });
    expect(find.text('Current project update'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Current project update')).dx, 0);
  });
}

Future<void> _bringIntoView(
  WidgetTester tester,
  ScrollController controller,
  Finder finder,
) async {
  controller.jumpTo(
    (controller.offset +
            tester.getTopLeft(finder).dy -
            controller.position.viewportDimension / 2)
        .clamp(
          controller.position.minScrollExtent,
          controller.position.maxScrollExtent,
        ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> _entry(String rkey, String text) => {
  'kind': 'linkedPost',
  'post': postWirePayload(rkey: rkey, text: text),
};

Map<String, dynamic> _projectEntry(String rkey, String text, String status) => {
  'kind': 'projectUpdate',
  'post': {
    ...postWirePayload(rkey: rkey, text: text),
    'project': {
      'common': {
        'craftType': 'knitting',
        'status': status,
        'title': 'Project title canary',
      },
    },
  },
};

void _respond(
  RequestOptions options,
  RequestInterceptorHandler handler,
  List<Map<String, dynamic>> items, {
  String? cursor,
}) {
  handler.resolve(
    Response<Map<String, dynamic>>(
      requestOptions: options,
      data: {'items': items, 'cursor': cursor},
    ),
  );
}

Future<ScrollController> _openTimeline(
  WidgetTester tester,
  void Function(RequestOptions, RequestInterceptorHandler) respond, {
  bool settle = true,
}) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
  addTearDown(dio.close);
  dio.interceptors.add(InterceptorsWrapper(onRequest: respond));
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: CustomScrollView(
            controller: controller,
            slivers: [
              SliverToBoxAdapter(
                child: ProjectHistoryTimeline(
                  post: postFixture().copyWith(
                    project: const Project(
                      common: ProjectCommon(craftType: 'knitting'),
                    ),
                    projectNavigation: {'hasHistory': true},
                  ),
                  child: const SizedBox(
                    height: 160,
                    child: Text('Current project update'),
                  ),
                ),
              ),
              const SliverToBoxAdapter(
                child: SizedBox(height: 800, child: Text('Comments')),
              ),
            ],
          ),
        ),
      ),
      GoRoute(
        path: '/posts/:did/:rkey',
        builder: (context, state) => Scaffold(
          body: Text(
            'Opened ${state.pathParameters['did']}/${state.pathParameters['rkey']}',
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        browsingContextProvider.overrideWith(_HistoryBrowsingContext.new),
        projectRelationshipsApiProvider.overrideWithValue(
          ProjectRelationshipsApi(dio),
        ),
      ],
      child: MaterialApp.router(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 16));
  }
  return controller;
}

class _HistoryBrowsingContext extends BrowsingContextNotifier {
  @override
  BrowsingContext build() => const GuestBrowsingContext(epoch: 1);
}
