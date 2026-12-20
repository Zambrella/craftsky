import 'dart:async';

import 'package:craftsky_app/app.dart';
import 'package:craftsky_app/app_dependencies.dart';
import 'package:craftsky_app/auth/models/active_account_initialization.dart';
import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/pages/welcome_page.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/pages/feed_page.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/home/pages/home_page.dart';
import 'package:craftsky_app/initialization_error_screen.dart';
import 'package:craftsky_app/initialization_loading_screen.dart';
import 'package:craftsky_app/safety/safety_guide_page.dart';
import 'package:craftsky_app/service_status/providers/service_status_controller.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/messaging/scaffold_messenger_impl.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:flutter/services.dart' show JSONMethodCodec, MethodCall;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/auth_session_fakes.dart';
import 'fakes/fake_service_status_repository.dart';
import 'feed/fakes/fake_post_repository.dart';
import 'test_support/diagnostic_evidence.dart';
import 'test_support/member_browsing_context.dart'
    show testDefaultHomeFeedPreferencesOverride;

final class _DelayedAuthSession extends AuthSession {
  new(this.result);

  final Future<AuthState> result;

  @override
  Future<AuthState> build() => result;
}

final class _RegistryStorage implements SessionRegistryStorage {
  SessionRegistry value = SessionRegistry.empty();

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}

final _accountInitializationGenerationProvider =
    NotifierProvider<_AccountInitializationGeneration, int>(
      _AccountInitializationGeneration.new,
    );

final class _AccountInitializationGeneration extends Notifier<int> {
  @override
  int build() => 0;

  void advance() => state++;
}

void main() {
  group('App initialisation', () {
    late SharedPreferences prefs;
    late List<LogRecord> records;
    late StreamSubscription<LogRecord> logSub;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      records = <LogRecord>[];
      logSub = Logger.root.onRecord.listen(records.add);
    });

    tearDown(() async {
      await logSub.cancel();
    });

    AppDependencies stubDeps() => AppDependencies(
      packageInfo: PackageInfo(
        appName: 'craftsky_app',
        packageName: 'social.craftsky.app',
        version: '1.0.0',
        buildNumber: '1',
      ),
      deviceInfo: CraftskyDeviceInfo(
        platform: 'Test',
        deviceId: 'test',
        model: 'test',
        brand: 'test',
        osVersion: '0',
      ),
      sharedPreferences: prefs,
      appVersion: Version.parse('1.0.0'),
    );

    // Asserts that the active MaterialApp in the tree has been wired
    // with the production MessengerScope and scaffoldMessengerKey.
    void expectWiring(WidgetTester tester) {
      final context = tester.element(find.byType(MaterialApp));
      expect(MessengerScope.of(context), same(defaultAppMessenger));

      final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(materialApp.scaffoldMessengerKey, same(appScaffoldMessengerKey));
    }

    testWidgets('loading state renders StitchProgressIndicator', (
      tester,
    ) async {
      // Future never completes → appDependenciesProvider stays in AsyncLoading.
      final completer = Completer<AppDependencies>();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            serviceStatusRepositoryProvider.overrideWithValue(
              const NormalServiceStatusRepository(),
            ),
            appDependenciesProvider.overrideWith((ref) => completer.future),
          ],
          child: const App(),
        ),
      );

      // StitchProgressIndicator spins forever (AnimationController.repeat);
      // pumpAndSettle would time out. A single pump is enough — the initial
      // build is synchronous in pumpWidget.
      await tester.pump();

      expect(find.byType(StitchProgressIndicator), findsOneWidget);
      expect(find.byType(WelcomePage), findsNothing);
      expect(find.byType(InitializationErrorScreen), findsNothing);
    });

    testWidgets(
      'cold start preserves one loading presentation through account init',
      (tester) async {
        final dependencies = Completer<AppDependencies>();
        final accountInitialization = Completer<ActiveAccountInitialization?>();
        var accountInitializationStarts = 0;
        var initializationResolutions = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              serviceStatusRepositoryProvider.overrideWithValue(
                const NormalServiceStatusRepository(),
              ),
              appDependenciesProvider.overrideWith(
                (ref) => dependencies.future,
              ),
              activeAccountInitializationProvider.overrideWith((ref) {
                accountInitializationStarts++;
                return accountInitialization.future;
              }),
              authSessionProvider.overrideWith(SignedOutAuthSession.new),
              secureSessionRegistryStorageProvider.overrideWithValue(
                _RegistryStorage(),
              ),
            ],
            child: App(
              onInitializationResolved: () => initializationResolutions++,
            ),
          ),
        );
        await tester.pump();

        final initialLoadingElement = tester.element(
          find.byType(InitializationLoadingScreen),
        );
        expect(accountInitializationStarts, 1);
        expect(initializationResolutions, 0);

        dependencies.complete(stubDeps());
        await tester.pump();
        await tester.pump();

        expect(accountInitializationStarts, 1);
        expect(initializationResolutions, 0);
        expect(find.byType(InitializationLoadingScreen), findsOneWidget);
        expect(
          tester.element(find.byType(InitializationLoadingScreen)),
          same(initialLoadingElement),
        );
        expect(find.byType(WelcomePage), findsNothing);

        accountInitialization.complete(null);
        await tester.pumpAndSettle();

        expect(find.byType(InitializationLoadingScreen), findsNothing);
        expect(find.byType(WelcomePage), findsOneWidget);
        expect(initializationResolutions, 1);

        await tester.pump();
        expect(initializationResolutions, 1);
      },
    );

    for (final delivery in ['normal', 'initial URL', 'during loading']) {
      testWidgets(
        'cold start keeps splash until signed-in routing is ready ($delivery)',
        (
          tester,
        ) async {
          const url = 'https://app.craftsky.social/';
          if (delivery == 'initial URL') {
            tester.platformDispatcher.defaultRouteNameTestValue = url;
            addTearDown(
              tester.platformDispatcher.clearDefaultRouteNameTestValue,
            );
          }
          Future<void> sendLink(String location) async {
            await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
              'flutter/navigation',
              const JSONMethodCodec().encodeMethodCall(
                MethodCall('pushRouteInformation', {'location': location}),
              ),
              (_) {},
            );
            await tester.pump();
          }

          final auth = Completer<AuthState>();
          var initializationResolutions = 0;
          final storage = _RegistryStorage()
            ..value = SessionRegistry.empty().upsertAndActivate(
              token: 'token',
              did: 'did:plc:test',
              handle: 'test.test',
            );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                serviceStatusRepositoryProvider.overrideWithValue(
                  const NormalServiceStatusRepository(),
                ),
                appDependenciesProvider.overrideWith((ref) async => stubDeps()),
                activeAccountInitializationProvider.overrideWith(
                  (ref) => completedActiveAccountInitialization(),
                ),
                authSessionProvider.overrideWith(
                  () => _DelayedAuthSession(auth.future),
                ),
                testDefaultHomeFeedPreferencesOverride,
                secureSessionRegistryStorageProvider.overrideWithValue(storage),
                postRepositoryProvider.overrideWithValue(
                  FakePostRepository(
                    onListTimeline: ({cursor, limit}) async =>
                        const TimelinePage(items: []),
                  ),
                ),
              ],
              child: App(
                onInitializationResolved: () => initializationResolutions++,
              ),
            ),
          );
          await tester.pump();
          await tester.pump();

          expect(find.byType(InitializationLoadingScreen), findsOneWidget);
          expect(find.byType(WelcomePage), findsNothing);
          expect(initializationResolutions, 0);

          if (delivery == 'during loading') {
            await sendLink('$url?source=following');
            await tester.pump(const Duration(milliseconds: 50));
            expect(
              find.byType(InitializationLoadingScreen, skipOffstage: false),
              findsOneWidget,
            );
          }
          auth.complete(SignedIn(did: 'did:plc:test', handle: 'test.test'));
          await tester.pump();
          expect(find.byType(WelcomePage), findsNothing);
          await tester.pumpAndSettle();

          expect(find.byType(WelcomePage), findsNothing);
          expect(find.byType(FeedPage), findsOneWidget);
          expect(initializationResolutions, 1);
          final home = tester.widget<HomePage>(find.byType(HomePage));
          expect(
            home.source,
            delivery == 'during loading' ? 'following' : null,
          );
          if (delivery == 'initial URL') {
            await sendLink('${url}safety');
            await tester.pumpAndSettle();
            expect(find.byType(SafetyGuidePage), findsOneWidget);
            await sendLink(url);
            await tester.pumpAndSettle();
            expect(find.byType(SafetyGuidePage), findsNothing);
            expect(find.byType(FeedPage), findsOneWidget);
          }
        },
      );
    }

    testWidgets(
      'cold-start account failure logs safely and opens account recovery',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              serviceStatusRepositoryProvider.overrideWithValue(
                const NormalServiceStatusRepository(),
              ),
              appDependenciesProvider.overrideWith(
                (ref) async => stubDeps(),
              ),
              activeAccountInitializationProvider.overrideWith(
                (ref) async => throw StateError(
                  'did:plc:secret token-secret preferences unavailable',
                ),
              ),
              authSessionProvider.overrideWith(SignedOutAuthSession.new),
              secureSessionRegistryStorageProvider.overrideWithValue(
                _RegistryStorage(),
              ),
            ],
            child: const App(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('We couldn’t load this account'), findsOneWidget);
        final initializationLogs = records.where(
          (record) =>
              record.loggerName == 'ActiveAccountInitialization' &&
              record.level == Level.SEVERE,
        );
        expect(initializationLogs, hasLength(1));
        expect(
          initializationLogs.single.message,
          'Active account failed to initialize',
        );
        expect(initializationLogs.single.error, isA<StateError>());
        expect(initializationLogs.single.stackTrace, isNotNull);
        final selected = selectDiagnosticRecord(initializationLogs.single);
        expect(selected['cause'].toString(), contains('StateError'));
        for (final private in [
          'did:plc:secret',
          'token-secret',
          'preferences unavailable',
        ]) {
          expect(selected.toString(), isNot(contains(private)));
        }
        final local = <String>[];
        DiagnosticEmitter(
          platformSink: local.add,
        ).emitLocal(initializationLogs.single);
        writeDiagnosticEvidence('flutter-account-initialization', local: local);
      },
    );

    testWidgets(
      'later account initialization stays inside the ready router app',
      (tester) async {
        final firstInitialization = Completer<ActiveAccountInitialization?>();
        final laterInitialization = Completer<ActiveAccountInitialization?>();
        var accountInitializationStarts = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              serviceStatusRepositoryProvider.overrideWithValue(
                const NormalServiceStatusRepository(),
              ),
              appDependenciesProvider.overrideWith(
                (ref) async => stubDeps(),
              ),
              activeAccountInitializationProvider.overrideWith((ref) {
                final generation = ref.watch(
                  _accountInitializationGenerationProvider,
                );
                accountInitializationStarts++;
                return generation == 0
                    ? firstInitialization.future
                    : laterInitialization.future;
              }),
              authSessionProvider.overrideWith(SignedOutAuthSession.new),
              secureSessionRegistryStorageProvider.overrideWithValue(
                _RegistryStorage(),
              ),
            ],
            child: const App(),
          ),
        );
        await tester.pump();

        firstInitialization.complete(null);
        await tester.pumpAndSettle();

        final readyMaterialApp = tester.element(find.byType(MaterialApp));
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig,
          isNotNull,
        );
        expect(find.byType(WelcomePage), findsOneWidget);

        await tester.ensureVisible(find.text('Explore CraftSky'));
        await tester.tap(find.text('Explore CraftSky'));
        await tester.pumpAndSettle();
        expect(find.byType(HomePage), findsOneWidget);

        tester
            .container()
            .read(_accountInitializationGenerationProvider.notifier)
            .advance();
        for (
          var pumpCount = 0;
          pumpCount < 10 && accountInitializationStarts < 2;
          pumpCount++
        ) {
          await tester.pump();
        }

        expect(accountInitializationStarts, 2);
        expect(find.byType(InitializationLoadingScreen), findsOneWidget);
        expect(
          tester.element(find.byType(MaterialApp)),
          same(readyMaterialApp),
        );
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig,
          isNotNull,
        );

        laterInitialization.complete(null);
        await tester.pumpAndSettle();

        expect(find.byType(HomePage), findsOneWidget);
        expect(find.byType(WelcomePage), findsNothing);
        expect(find.text('Your craft. Your community.'), findsOneWidget);
        expect(
          tester.element(find.byType(MaterialApp)),
          same(readyMaterialApp),
        );
      },
    );

    testWidgets('error state renders InitializationErrorScreen', (
      tester,
    ) async {
      var initializationResolutions = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            serviceStatusRepositoryProvider.overrideWithValue(
              const NormalServiceStatusRepository(),
            ),
            appDependenciesProvider.overrideWith(
              (ref) async => throw Exception('boot failed'),
            ),
          ],
          child: App(
            onInitializationResolved: () => initializationResolutions++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InitializationErrorScreen), findsOneWidget);
      expect(find.text('Initialization Failed'), findsOneWidget);
      expect(
        find.text("CraftSky couldn't finish starting. Please try again."),
        findsOneWidget,
      );
      expect(find.text('Exception: boot failed'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'Retry'), findsOneWidget);
      expect(initializationResolutions, 1);
    });

    testWidgets('retry invalidates the provider and recovers to WelcomePage', (
      tester,
    ) async {
      var attempt = 0;

      await tester.pumpWidget(
        ProviderScope(
          // Disable Riverpod 3.x auto-retry so this test only advances past
          // the error state via the explicit Retry-button tap below.
          // ProviderContainer.defaultRetry schedules a delayed rebuild on
          // AsyncError, which would race `pumpAndSettle` to AsyncData before
          // the test gets to see the error state at all.
          retry: (_, _) => null,
          overrides: [
            serviceStatusRepositoryProvider.overrideWithValue(
              const NormalServiceStatusRepository(),
            ),
            appDependenciesProvider.overrideWith((ref) async {
              attempt++;
              if (attempt == 1) {
                throw Exception('boot failed');
              }
              return stubDeps();
            }),
            authSessionProvider.overrideWith(SignedOutAuthSession.new),
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(),
            ),
          ],
          child: const App(),
        ),
      );
      await tester.pumpAndSettle();

      // Sanity check: we're in the error state before the retry.
      expect(find.byType(InitializationErrorScreen), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(find.byType(WelcomePage), findsOneWidget);
      expect(find.byType(InitializationErrorScreen), findsNothing);
      expect(attempt, 2);
    });

    testWidgets(
      'logs one severe record per transition into error (not per rebuild)',
      (tester) async {
        bool isInitSevere(LogRecord r) =>
            r.level == Level.SEVERE &&
            r.message == 'App dependencies failed to initialize';

        final overrides = [
          appDependenciesProvider.overrideWith(
            (ref) async => throw Exception('boot failed'),
          ),
        ];

        await tester.pumpWidget(
          ProviderScope(
            // Disable Riverpod 3.x auto-retry — otherwise the default
            // exponential-backoff retry keeps re-running the failing
            // builder, and each new AsyncError transition refires the
            // severe log, defeating this test's whole point.
            retry: (_, _) => null,
            overrides: overrides,
            child: const App(key: ValueKey('app-1')),
          ),
        );
        await tester.pumpAndSettle();

        expect(records.where(isInitSevere), hasLength(1));

        // Force App.build to run again with a fresh ValueKey. The
        // ProviderScope (and its cached AsyncError for
        // appDependenciesProvider) should persist across this second
        // pumpWidget call because the widget type at the root position
        // matches and the overrides list instance is identical — Flutter
        // reuses the Element, and ProviderScope's Element owns the
        // ProviderContainer. Riverpod's WidgetRef.listen has no
        // fireImmediately flag (by design — see flutter_riverpod 3.x
        // consumer.dart:496), so a new registration on an already-errored
        // provider does NOT fire. If someone refactors the logging out of
        // ref.listen and into App.build proper, the second pumpAndSettle
        // below would produce a second SEVERE record and this assertion
        // would fail.
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: overrides,
            child: const App(key: ValueKey('app-2')),
          ),
        );
        await tester.pumpAndSettle();

        expect(records.where(isInitSevere), hasLength(1));
      },
    );

    testWidgets(
      '_LoadingApp wires MessengerScope and scaffoldMessengerKey',
      (tester) async {
        // Keep appDependenciesProvider in flight forever so we render the
        // _LoadingApp branch, which is the cheapest of the three branches to
        // pump (no router, no theme dependencies that need the full deps).
        final neverComplete = Completer<AppDependencies>();
        // tidy on tear-down
        addTearDown(() => neverComplete.completeError('test teardown'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              serviceStatusRepositoryProvider.overrideWithValue(
                const NormalServiceStatusRepository(),
              ),
              appDependenciesProvider.overrideWith(
                (ref) => neverComplete.future,
              ),
            ],
            child: const App(),
          ),
        );

        expectWiring(tester);
      },
    );

    testWidgets(
      '_ReadyApp wires MessengerScope and scaffoldMessengerKey',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              serviceStatusRepositoryProvider.overrideWithValue(
                const NormalServiceStatusRepository(),
              ),
              appDependenciesProvider.overrideWith(
                (ref) async => stubDeps(),
              ),
              authSessionProvider.overrideWith(SignedOutAuthSession.new),
              secureSessionRegistryStorageProvider.overrideWithValue(
                _RegistryStorage(),
              ),
            ],
            child: const App(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(WelcomePage), findsOneWidget);
        expectWiring(tester);
      },
    );

    testWidgets(
      '_ErrorApp wires MessengerScope and scaffoldMessengerKey',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            // Disable auto-retry to keep the provider in the error state.
            retry: (_, _) => null,
            overrides: [
              serviceStatusRepositoryProvider.overrideWithValue(
                const NormalServiceStatusRepository(),
              ),
              appDependenciesProvider.overrideWith(
                (ref) async => throw Exception('boot failed'),
              ),
            ],
            child: const App(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(InitializationErrorScreen), findsOneWidget);
        expectWiring(tester);
      },
    );
  });
}
