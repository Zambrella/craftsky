import 'dart:async';
import 'dart:io';

import 'package:craftsky_app/app_dependencies.dart';
import 'package:craftsky_app/auth/models/active_account_initialization.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/auth/widgets/active_account_initialization_gate.dart';
import 'package:craftsky_app/initialization_error_screen.dart';
import 'package:craftsky_app/initialization_loading_screen.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/providers/app_language_provider.dart';
import 'package:craftsky_app/notifications/widgets/notification_effect_host.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/service_status/providers/service_status_controller.dart';
import 'package:craftsky_app/service_status/service_status_router_config.dart';
import 'package:craftsky_app/service_status/status_destinations.dart';
import 'package:craftsky_app/service_status/widgets/service_status_host.dart';
import 'package:craftsky_app/service_status/widgets/service_status_lifecycle_host.dart';
import 'package:craftsky_app/settings/providers/account_deletion_controller.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/messaging/scaffold_messenger_impl.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:craftsky_app/theme/text_scale_factor_clamper.dart';
import 'package:craftsky_app/theme/theme_notifier.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

final _log = Logger('App');

class App extends ConsumerStatefulWidget {
  const new({
    this.onInitializationResolved = FlutterNativeSplash.remove,
    super.key,
  });

  final VoidCallback onInitializationResolved;

  @override
  ConsumerState<App> createState() => _AppState();
}

class _AppState extends ConsumerState<App> with WidgetsBindingObserver {
  String? _pendingHome;
  bool _routerReady = false;
  bool _authRouterAnnounced = false;

  ProviderSubscription<AsyncValue<ActiveAccountInitialization?>>?
  _coldStartAccountInitialization;
  bool _coldStartComplete = false;
  bool _hasBuilt = false;
  bool _initializationResolutionScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final subscription = ref.listenManual(
      activeAccountInitializationProvider,
      _onAccountInitializationChanged,
    );
    _coldStartAccountInitialization = subscription;
    _onAccountInitializationChanged(null, subscription.read());
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation information) async {
    final home = websiteHomeLocation(information.uri);
    if (home == null) return false;
    // The temporary MaterialApp would otherwise push another loading page.
    if (_routerReady) {
      ref.read(goRouterProvider).go(home);
    } else {
      _pendingHome = home;
    }
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onAccountInitializationChanged(
    AsyncValue<ActiveAccountInitialization?>? previous,
    AsyncValue<ActiveAccountInitialization?> next,
  ) {
    if (_coldStartComplete || next is AsyncLoading) return;

    if (next case AsyncError(:final error, :final stackTrace)) {
      logActiveAccountInitializationFailure(
        error,
        stackTrace,
        accountDid: ref
            .read(sessionRegistryProvider)
            .value
            ?.activeLease
            ?.session
            .account
            .did,
      );
    }
    _coldStartComplete = true;
    _coldStartAccountInitialization?.close();
    _coldStartAccountInitialization = null;
    if (_hasBuilt && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    _hasBuilt = true;
    // Log init failures once per transition into error, not on every rebuild.
    ref.listen(appDependenciesProvider, (prev, next) {
      if (next case AsyncError(:final error, :final stackTrace)) {
        _log.severe('App dependencies failed to initialize', error, stackTrace);
      }
    });

    final depsAsync = ref.watch(appDependenciesProvider);
    // The router reads authSessionProvider synchronously on its first redirect.
    // Account initialization can finish before that async projection does;
    // mounting the router in between briefly renders its /welcome default.
    final authReady = ref.watch(authSessionProvider) is! AsyncLoading;
    final initializationResolved = switch (depsAsync) {
      AsyncData() => _coldStartComplete && authReady,
      AsyncError() => true,
      _ => false,
    };
    _routerReady = depsAsync is AsyncData && initializationResolved;
    if (_routerReady && !_authRouterAnnounced && Platform.isAndroid) {
      _authRouterAnnounced = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _routerReady) {
          unawaited(
            ref.read(authRouterReadyProvider)(
              (id) => ref
                  .read(accountDeletionControllerProvider.notifier)
                  .cancelPendingIntent(id),
            ),
          );
        }
      });
    }
    if (_routerReady && _pendingHome != null) {
      // Set the first location before MaterialApp.router mounts.
      ref.read(goRouterProvider).go(_pendingHome!);
      _pendingHome = null;
    }
    ref
      ..watch(deletionCancellationRecoveryProvider)
      ..watch(serviceStatusControllerProvider);
    if (initializationResolved ||
        ref.read(serviceStatusControllerProvider.notifier).blockingActive) {
      _scheduleInitializationResolved();
    }

    return ServiceStatusLifecycleHost(
      child: switch (depsAsync) {
        AsyncData() when _coldStartComplete && authReady => const _ReadyApp(),
        AsyncData() => const _LoadingApp(),
        AsyncError(:final error) => _ErrorApp(error: error),
        _ => const _LoadingApp(),
      },
    );
  }

  void _scheduleInitializationResolved() {
    if (_initializationResolutionScheduled) return;
    _initializationResolutionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onInitializationResolved();
    });
  }
}

class _ReadyApp extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // NOTE: Riverpod codegen strips the `Notifier` suffix from class-based
    // notifiers, so the generated provider is `themeModeProvider`, not
    // `themeModeNotifierProvider`.
    final themeMode = ref.watch(themeModeProvider);
    final router = ref.watch(serviceStatusRouterConfigProvider);
    final appLanguage = ref.watch(appLanguageProvider);

    return MessengerScope(
      messenger: defaultAppMessenger,
      child: MaterialApp.router(
        scaffoldMessengerKey: appScaffoldMessengerKey,
        onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
        theme: AppTheme.lightThemeData,
        darkTheme: AppTheme.darkThemeData,
        themeMode: themeMode,
        debugShowCheckedModeBanner: false,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: appLanguage,
        routerConfig: router,
        builder: (context, child) {
          // Media and billing plugins still read the SDK's design state.
          // ignore: deprecated_member_use
          return MaterialUiCompatibilityBridge(
            child: TextScaleFactorClamper(
              child: FormFactorWidget(
                child: ServiceStatusHost(
                  onDestination: (destination) async =>
                      activateStatusDestination(
                        ref.read(goRouterProvider),
                        destination,
                      ),
                  child: NotificationEffectHost(
                    child: ActiveAccountInitializationGate(
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LoadingApp extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return MessengerScope(
      messenger: defaultAppMessenger,
      child: MaterialApp(
        scaffoldMessengerKey: appScaffoldMessengerKey,
        theme: AppTheme.lightThemeData,
        darkTheme: AppTheme.darkThemeData,
        debugShowCheckedModeBanner: false,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Keep SDK-based plugin themes and localizations available.
        // ignore: deprecated_member_use
        builder: (context, child) => MaterialUiCompatibilityBridge(
          child: ServiceStatusHost(child: child ?? const SizedBox.shrink()),
        ),
        home: const ServiceStatusBackGuard(
          child: InitializationLoadingScreen(),
        ),
      ),
    );
  }
}

class _ErrorApp extends ConsumerWidget {
  const new({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MessengerScope(
      messenger: defaultAppMessenger,
      child: MaterialApp(
        scaffoldMessengerKey: appScaffoldMessengerKey,
        theme: AppTheme.lightThemeData,
        darkTheme: AppTheme.darkThemeData,
        debugShowCheckedModeBanner: false,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Keep SDK-based plugin themes and localizations available.
        // ignore: deprecated_member_use
        builder: (context, child) => MaterialUiCompatibilityBridge(
          child: ServiceStatusHost(child: child ?? const SizedBox.shrink()),
        ),
        home: ServiceStatusBackGuard(
          child: InitializationErrorScreen(
            error: error,
            onRetry: () => ref.invalidate(appDependenciesProvider),
          ),
        ),
      ),
    );
  }
}
