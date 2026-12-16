import 'dart:ui' show Tristate;

import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/widgets/account_avatar.dart';
import 'package:craftsky_app/chat/data/chat_repository.dart';
import 'package:craftsky_app/chat/models/chat_conversation.dart';
import 'package:craftsky_app/chat/models/chat_identifier.dart';
import 'package:craftsky_app/chat/models/chat_state.dart';
import 'package:craftsky_app/chat/providers/chat_providers.dart';
import 'package:craftsky_app/chat/widgets/chat_session_scope.dart';
import 'package:craftsky_app/chat/widgets/chat_unread_icon.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/pages/feed_page.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/notifications/data/notification_repository.dart';
import 'package:craftsky_app/notifications/providers/notification_repository_provider.dart';
import 'package:craftsky_app/profile/providers/profile_reselect_provider.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/router/app_shell.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_card.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_divider.dart';
import 'package:craftsky_app/theme/craftsky_floating_action_button.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/auth_session_fakes.dart';
import '../fakes/recording_messenger.dart';
import '../feed/fakes/fake_post_repository.dart';
import '../test_support/deterministic_pump.dart';

void main() {
  testWidgets('returning to the app refreshes access outside billing', (
    tester,
  ) async {
    var reads = 0;
    await _pumpShell(
      tester,
      const Size(500, 900),
      onSubscriptionAccess: () => reads++,
    );
    final initialReads = reads;
    expect(initialReads, greaterThan(0));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(reads, initialReads);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(reads, greaterThan(initialReads));
  });
  testWidgets('Home, Search, Messages lead bottom navigation and drawer', (
    tester,
  ) async {
    final router = await _pumpShell(tester, const Size(500, 900));
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.destinations.cast<NavigationDestination>().map((d) => d.label), [
      'Home',
      'Search',
      'Messages',
      'Notifications',
      'Profile',
    ]);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    final drawer = find.byType(Drawer);
    final tiles = tester
        .widgetList<ListTile>(
          find.descendant(of: drawer, matching: find.byType(ListTile)),
        )
        .toList();
    expect(tiles.where((tile) => tile.dense != true), hasLength(9));
    final messages = find.descendant(
      of: drawer,
      matching: find.widgetWithText(ListTile, 'Messages'),
    );
    expect(
      tester.getTopLeft(messages).dy,
      greaterThan(
        tester.getTopLeft(find.widgetWithText(ListTile, 'Search')).dy,
      ),
    );
    expect(
      tester.getTopLeft(messages).dy,
      lessThan(
        tester.getTopLeft(find.widgetWithText(ListTile, 'Notifications')).dy,
      ),
    );
    await tester.tap(messages);
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, '/messages');
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
  });

  testWidgets('Messages is third in the rail', (tester) async {
    final router = await _pumpShell(tester, const Size(1200, 900));
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.destinations, hasLength(9));
    expect(
      tester.getTopLeft(find.text('Messages')).dy,
      greaterThan(tester.getTopLeft(find.text('Search')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Messages')).dy,
      lessThan(tester.getTopLeft(find.text('Notifications')).dy),
    );
    await tester.tap(find.text('Messages'));
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, '/messages');
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      2,
    );
  });

  for (final wide in [false, true]) {
    testWidgets(
      'FG-002 Messages badge refreshes from Feed in '
      '${wide ? 'rail' : 'drawer'}',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final chat = _ChatRepository();
          final router = await _pumpShell(
            tester,
            Size(wide ? 1200 : 500, 900),
            chatRepository: chat,
          );
          if (!wide) {
            await tester.tap(find.byTooltip('Open navigation menu'));
            await tester.pumpAndSettle();
          }
          await tester.ensureVisible(
            find.descendant(
              of: find.byType(wide ? NavigationRail : Drawer),
              matching: find.text('Messages'),
            ),
          );
          await tester.pumpAndSettle();
          final icons = find.byType(ChatUnreadIcon);
          expect(icons, findsWidgets);
          expect(
            find.descendant(of: icons, matching: find.byType(Badge)),
            findsNothing,
          );
          final initialLists = chat.listCalls;
          for (final count in [7, 100, 0]) {
            chat.accepted = count;
            chat.revision++;
            await tester.pump(const Duration(seconds: 30));
            await tester.pumpAndSettle();
            expect(router.state.matchedLocation, '/feed');
            expect(chat.listCalls, greaterThan(initialLists));
            final badges = find.descendant(
              of: icons,
              matching: find.byType(Badge),
            );
            if (count == 0) {
              expect(badges, findsNothing);
            } else {
              expect(
                find.descendant(
                  of: badges,
                  matching: find.text(count == 100 ? '99+' : '$count'),
                ),
                findsWidgets,
              );
            }
            if (count != 0) {
              final label = count == 100 ? '99+' : '$count';
              expect(
                find.bySemanticsLabel(
                  RegExp(
                    '${RegExp.escape(label)} unread conversations',
                  ),
                ),
                findsWidgets,
              );
            }
            expect(
              find.descendant(of: icons, matching: find.text('17')),
              findsNothing,
            );
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  for (final surface in [
    'bottom bar',
    'drawer',
    'rail',
    'authenticated rail',
  ]) {
    testWidgets('reselecting Profile from $surface requests the top', (
      tester,
    ) async {
      final large = surface.contains('rail');
      final router = await _pumpShell(
        tester,
        Size(large ? 1200 : 500, 800),
        wrapInAuthenticatedShell: surface == 'authenticated rail',
      );
      router.go('/profile');
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppShell)),
      );
      final before = container.read(profileReselectProvider);
      if (surface == 'drawer') {
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Profile'));
      } else {
        await tester.tap(
          find.descendant(
            of: find.byType(large ? NavigationRail : NavigationBar),
            matching: find.text('Profile'),
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(router.state.matchedLocation, '/profile');
      expect(container.read(profileReselectProvider), before + 1);
    });

    testWidgets(
      'reselecting Home from $surface scrolls and refreshes the feed',
      (tester) async {
        var loads = 0;
        final large = surface.contains('rail');
        final router = await _pumpShell(
          tester,
          Size(large ? 1200 : 500, 800),
          wrapInAuthenticatedShell: surface == 'authenticated rail',
          onFeedLoad: () => loads++,
        );
        final scrollView = find.byType(CustomScrollView);
        await tester.drag(scrollView, const Offset(0, -1100));
        await tester.pumpAndSettle();
        final controller = tester
            .widget<CustomScrollView>(scrollView)
            .controller!;
        expect(controller.offset, greaterThan(500));
        expect(loads, 1);

        Future<void> tapHome() async {
          if (surface == 'drawer') {
            await tester.tap(find.byTooltip('Open navigation menu'));
            await tester.pumpAndSettle();
            await tester.tap(find.widgetWithText(ListTile, 'Home'));
          } else {
            await tester.tap(
              find.descendant(
                of: find.byType(large ? NavigationRail : NavigationBar),
                matching: find.text('Home'),
              ),
            );
          }
          await tester.pumpAndSettle();
        }

        await tapHome();
        expect(router.state.matchedLocation, '/feed');
        expect(controller.offset, controller.position.minScrollExtent);
        expect(loads, 2);
        expect(find.byType(Drawer), findsNothing);

        // Home also refreshes when the feed is already at the top.
        await tapHome();
        expect(loads, 3);

        router.go('/search');
        await tester.pumpAndSettle();
        await tapHome();
        expect(router.state.matchedLocation, '/feed');
        expect(loads, 3);
      },
    );
  }

  testWidgets('compact shell drawer opens the shared Feedback destination', (
    tester,
  ) async {
    Uri? openedUri;
    var confirmationCalls = 0;
    final router = await _pumpShell(
      tester,
      const Size(500, 800),
      linkLauncher: (uri) async {
        openedUri = uri;
        return true;
      },
      confirmOpenLink: (_, _) async {
        confirmationCalls++;
        return false;
      },
    );

    await tester.dragFrom(const Offset(0, 400), const Offset(320, 0));
    await tester.pumpAndSettle();

    final drawer = find.byType(Drawer);
    expect(drawer, findsOneWidget);
    for (final label in [
      'Home',
      'Search',
      'Notifications',
      'Profile',
      'Saved',
      'Scheduled',
      'Drafts',
      'Settings',
      'Terms',
      'Privacy',
      'Feedback',
    ]) {
      expect(
        find.descendant(of: drawer, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(find.textContaining('@'), findsNothing);
    expect(
      tester
          .state<ScrollableState>(
            find.descendant(of: drawer, matching: find.byType(Scrollable)),
          )
          .position
          .maxScrollExtent,
      0,
    );

    await tester.tap(
      find.descendant(of: drawer, matching: find.text('Feedback')),
    );
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/feed');
    expect(find.byType(Drawer), findsNothing);
    expect(openedUri, isNull);
    expect(find.text('Report a child safety concern'), findsOneWidget);
    expect(find.text('Report a bug or share feedback'), findsOneWidget);
    await tester.tap(find.text('Report another safety concern'));
    await tester.pumpAndSettle();
    expect(find.byType(CraftskyDialog), findsOneWidget);
    expect(find.byType(BrandTextField), findsOneWidget);
    expect(openedUri, isNull);
    expect(confirmationCalls, 0);
  });

  testWidgets('shell drawer button opens the owning compact drawer', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(500, 800));

    await tester.tap(find.byTooltip('Open navigation menu'));
    await pumpUntilFound(
      tester,
      find.byType(Drawer),
      description: 'the compact navigation drawer to open',
    );

    expect(find.byType(Drawer), findsOneWidget);
    expect(
      find.descendant(of: find.byType(Drawer), matching: find.text('Home')),
      findsOneWidget,
    );
  });

  testWidgets('compact shell leaves the drawer edge drag width at default', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(500, 800));

    final scaffold = tester.widget<Scaffold>(
      find.byWidgetPredicate(
        (widget) => widget is Scaffold && widget.drawer != null,
      ),
    );
    expect(scaffold.drawerEdgeDragWidth, isNull);
  });

  testWidgets(
    'UIP-001 drawer is outlined, divider-free, and shows the profile avatar',
    (
      tester,
    ) async {
      await _pumpShell(tester, const Size(500, 800));
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      final drawerFinder = find.byType(Drawer);
      final drawer = tester.widget<Drawer>(drawerFinder);
      final shape = drawer.shape! as RoundedRectangleBorder;
      expect(shape.side.width, 1.5);
      expect(
        shape.side.color,
        Theme.of(tester.element(drawerFinder)).colorScheme.onSurface,
      );
      expect(
        shape.borderRadius.resolve(TextDirection.ltr).topRight.x,
        greaterThan(0),
      );
      expect(
        find.descendant(
          of: drawerFinder,
          matching: find.byType(CraftskyDivider),
        ),
        findsNothing,
      );

      final profileTile = find.widgetWithText(ListTile, 'Profile');
      expect(
        find.descendant(of: profileTile, matching: find.byType(AccountAvatar)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: profileTile,
          matching: find.byIcon(CraftskyIcons.profile),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('dark compact drawer has no outer border', (tester) async {
    await _pumpShell(tester, const Size(500, 800), themeMode: ThemeMode.dark);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    final drawer = tester.widget<Drawer>(find.byType(Drawer));
    final shape = drawer.shape! as RoundedRectangleBorder;

    expect(shape.side, BorderSide.none);
  });

  testWidgets('UIP-002 rail is divider-free and uses the profile avatar', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(1200, 800));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(CraftskyDivider), findsNothing);
    expect(find.byType(AccountAvatar), findsOneWidget);
    expect(find.byIcon(CraftskyIcons.profile), findsNothing);
  });

  testWidgets(
    'wide rail has one compose action outside its nine destinations',
    (
      tester,
    ) async {
      await _pumpShell(tester, const Size(1200, 900));

      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.destinations, hasLength(9));
      expect(rail.leading, isNull);
      expect(rail.trailing, isNotNull);
      expect(
        find.widgetWithText(CraftskyFloatingActionButton, 'New post'),
        findsOneWidget,
      );
      expect(
        tester
            .getSize(
              find.widgetWithText(CraftskyFloatingActionButton, 'New post'),
            )
            .height,
        44,
      );
      expect(
        tester
            .getTopLeft(
              find.widgetWithText(CraftskyFloatingActionButton, 'New post'),
            )
            .dy,
        greaterThan(tester.getTopLeft(find.text('Settings')).dy),
      );
      expect(
        tester
            .getTopLeft(
              find.widgetWithText(OutlinedButton, 'Feedback'),
            )
            .dy,
        greaterThan(
          tester
              .getTopLeft(
                find.widgetWithText(CraftskyFloatingActionButton, 'New post'),
              )
              .dy,
        ),
      );
      expect(
        tester
            .state<ScrollableState>(
              find.descendant(
                of: find.byType(NavigationRail),
                matching: find.byType(Scrollable),
              ),
            )
            .position
            .maxScrollExtent,
        0,
      );
    },
  );

  testWidgets('wide compose chooser opens without changing route', (
    tester,
  ) async {
    final router = await _pumpShell(tester, const Size(1200, 800));

    await tester.tap(
      find.widgetWithText(CraftskyFloatingActionButton, 'New post'),
    );
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/feed');
    expect(find.text('Regular post'), findsOneWidget);
    expect(find.text('Project post'), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
  });

  for (final (option, composerType, destination, location) in [
    ('Regular post', PostComposerSheet, null, '/feed'),
    ('Project post', ProjectComposerSheet, 'Search', '/search'),
  ]) {
    testWidgets(
      'wide $option composer uses active branch and keeps rail visible',
      (tester) async {
        final router = await _pumpShell(
          tester,
          const Size(1200, 800),
          wrapInAuthenticatedShell: true,
        );
        if (destination != null) {
          await tester.tap(find.text(destination));
          await tester.pumpAndSettle();
        }

        await tester.tap(
          find.widgetWithText(CraftskyFloatingActionButton, 'New post'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(option));
        await tester.pumpAndSettle();

        expect(router.state.matchedLocation, location);
        expect(find.byType(composerType), findsOneWidget);
        expect(find.byType(NavigationRail), findsOneWidget);
      },
    );
  }

  testWidgets('compact shell does not expose rail compose', (tester) async {
    await _pumpShell(tester, const Size(500, 800));

    expect(find.byType(CraftskyFloatingActionButton), findsNothing);
    expect(find.text('New post'), findsNothing);
  });

  testWidgets('UIP-009 rail selection uses primary theme colors', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(1200, 800));

    final railFinder = find.byType(NavigationRail);
    final theme = Theme.of(tester.element(railFinder));
    final railTheme = theme.navigationRailTheme;

    expect(railTheme.indicatorColor, theme.colorScheme.primary);
    expect(railTheme.selectedIconTheme?.color, theme.colorScheme.onPrimary);
    expect(railTheme.selectedLabelTextStyle?.color, theme.colorScheme.primary);
  });

  testWidgets('UIP-012 rail has only a content-edge border', (tester) async {
    await _pumpShell(tester, const Size(1200, 800));

    final railFinder = find.byType(NavigationRail);
    final outlinedSurface = find.ancestor(
      of: railFinder,
      matching: find.byWidgetPredicate(
        (widget) => widget is Material && widget.shape != null,
      ),
    );

    expect(outlinedSurface, findsOneWidget);
    final material = tester.widget<Material>(outlinedSurface);
    final shape = material.shape! as BorderDirectional;
    expect(shape.start, BorderSide.none);
    expect(shape.top, BorderSide.none);
    expect(shape.bottom, BorderSide.none);
    expect(shape.end.width, 1.5);
    expect(
      shape.end.color,
      Theme.of(tester.element(railFinder)).colorScheme.onSurface,
    );
    expect(material.clipBehavior, Clip.antiAlias);
  });

  testWidgets('CORR-004 hamburger exposes state and returns keyboard focus', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pumpShell(tester, const Size(500, 800));
    final menuButton = find.byTooltip('Open navigation menu');
    final menuSemantics = find.bySemanticsLabel('Open navigation menu');

    expect(
      tester.getSemantics(menuSemantics).flagsCollection.isExpanded,
      Tristate.isFalse,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byType(Drawer), findsOneWidget);
    expect(
      tester.getSemantics(menuSemantics).flagsCollection.isExpanded,
      Tristate.isTrue,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(Drawer), findsNothing);
    expect(
      tester.getSemantics(menuSemantics).flagsCollection.isExpanded,
      Tristate.isFalse,
    );
    expect(
      tester
          .widgetList<Focus>(
            find.descendant(of: menuButton, matching: find.byType(Focus)),
          )
          .any((focus) => focus.focusNode?.hasFocus ?? false),
      isTrue,
    );
    semantics.dispose();
  });

  testWidgets('compact drawer opens secondary route and dismisses', (
    tester,
  ) async {
    final router = await _pumpShell(tester, const Size(500, 800));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/saved');
    expect(find.byType(Drawer), findsNothing);
  });

  for (final (label, location) in const [
    ('Home', '/feed'),
    ('Search', '/search'),
    ('Notifications', '/notifications'),
    ('Profile', '/profile'),
    ('Saved', '/saved'),
    ('Scheduled', '/scheduled'),
    ('Drafts', '/drafts'),
    ('Settings', '/settings'),
    ('Messages', '/messages'),
  ]) {
    testWidgets('CORR-005 compact drawer selects $label once', (tester) async {
      var navigations = 0;
      final router = await _pumpShell(
        tester,
        const Size(500, 800),
        onRedirect: (redirectedLocation) {
          if (redirectedLocation == location) navigations += 1;
        },
      );
      navigations = 0;
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ListTile, label));
      await tester.pumpAndSettle();

      expect(router.state.matchedLocation, location);
      expect(navigations, location == '/feed' ? 0 : 1);
      expect(find.byType(Drawer), findsNothing);
    });
  }

  for (final (label, location) in const [
    ('Home', '/feed'),
    ('Search', '/search'),
    ('Notifications', '/notifications'),
    ('Profile', '/profile'),
    ('Saved', '/saved'),
    ('Scheduled', '/scheduled'),
    ('Drafts', '/drafts'),
    ('Settings', '/settings'),
    ('Messages', '/messages'),
  ]) {
    testWidgets('CORR-005 large rail selects $label once', (tester) async {
      var navigations = 0;
      final router = await _pumpShell(
        tester,
        const Size(1200, 800),
        onRedirect: (redirectedLocation) {
          if (redirectedLocation == location) navigations += 1;
        },
      );
      navigations = 0;

      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();

      expect(router.state.matchedLocation, location);
      expect(navigations, location == '/feed' ? 0 : 1);
    });
  }

  testWidgets('CORR-005 compact navigation surfaces retain active state', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(500, 800));

    final bottomBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bottomBar.destinations, hasLength(5));
    expect(bottomBar.selectedIndex, 0);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'Home')).selected,
      isTrue,
    );
    expect(
      tester
          .widgetList<ListTile>(
            find.descendant(
              of: find.byType(Drawer),
              matching: find.byType(ListTile),
            ),
          )
          .where((tile) => tile.selected),
      hasLength(1),
    );
  });

  testWidgets('UIP-023 only the rail uses the scaffold background', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(1200, 800));

    final rail = find.byType(NavigationRail);
    final railSurface = find.ancestor(
      of: rail,
      matching: find.byWidgetPredicate(
        (widget) => widget is Material && widget.shape != null,
      ),
    );
    final railTheme = Theme.of(tester.element(rail));

    expect(
      tester.widget<Material>(railSurface).color,
      railTheme.scaffoldBackgroundColor,
    );

    await _pumpShell(tester, const Size(500, 800));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    final drawer = find.byType(Drawer);
    final drawerTheme = Theme.of(tester.element(drawer));
    expect(
      tester.widget<Drawer>(drawer).backgroundColor,
      drawerTheme.extension<BrandSwatchTheme>()!.paper3,
    );
  });

  testWidgets('CORR-005 scrim and system Back dismiss without navigation', (
    tester,
  ) async {
    final router = await _pumpShell(tester, const Size(500, 800));

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(480, 400));
    await tester.pumpAndSettle();

    expect(find.byType(Drawer), findsNothing);
    expect(router.state.matchedLocation, '/feed');

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(Drawer), findsNothing);
    expect(router.state.matchedLocation, '/feed');
  });

  testWidgets('Android Back returns every top-level destination to Home', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    bool? frameworkHandlesBack;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          frameworkHandlesBack = call.arguments as bool;
        }
        return null;
      },
    );
    final router = await _pumpShell(
      tester,
      const Size(500, 800),
      platform: TargetPlatform.android,
      initialLocation: '/settings',
    );

    expect(router.state.matchedLocation, '/settings');
    expect(frameworkHandlesBack, isTrue);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, '/feed');

    for (final location in [
      '/search',
      '/messages',
      '/notifications',
      '/profile',
      '/saved',
      '/scheduled',
      '/drafts',
      '/projects',
    ]) {
      router.go(location);
      await tester.pumpAndSettle();

      expect(router.state.matchedLocation, location);
      expect(frameworkHandlesBack, isTrue, reason: location);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(router.state.matchedLocation, '/feed');
    }

    expect(frameworkHandlesBack, isFalse);
    expect(await tester.binding.handlePopRoute(), isFalse);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets(
    'Android Back closes child pages, dialogs, and the drawer first',
    (
      tester,
    ) async {
      final router = await _pumpShell(
        tester,
        const Size(500, 800),
        platform: TargetPlatform.android,
        initialLocation: '/settings/about',
      );

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(router.state.matchedLocation, '/settings');

      showDialog<void>(
        context: tester.element(find.text('/settings')),
        builder: (_) => const AlertDialog(title: Text('Dialog')),
      );
      await tester.pumpAndSettle();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Dialog'), findsNothing);
      expect(router.state.matchedLocation, '/settings');

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(router.state.matchedLocation, '/settings');

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(router.state.matchedLocation, '/feed');
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('iOS has no Home fallback for platform Back', (tester) async {
    final router = await _pumpShell(
      tester,
      const Size(500, 800),
      initialLocation: '/settings',
    );

    expect(await tester.binding.handlePopRoute(), isFalse);
    expect(router.state.matchedLocation, '/settings');
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('CORR-003 rapid drawer selection dispatches once', (
    tester,
  ) async {
    var savedNavigations = 0;
    final router = await _pumpShell(
      tester,
      const Size(500, 800),
      onRedirect: (location) {
        if (location == '/saved') savedNavigations += 1;
      },
    );
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    final savedTile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Saved'),
    );
    savedTile.onTap!.call();
    savedTile.onTap!.call();
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/saved');
    expect(savedNavigations, 1);
    expect(find.byType(Drawer), findsNothing);
  });

  testWidgets('CORR-003 rapid core selection dispatches once', (tester) async {
    var searchNavigations = 0;
    final router = await _pumpShell(
      tester,
      const Size(500, 800),
      onRedirect: (location) {
        if (location == '/search') searchNavigations += 1;
      },
    );
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    final searchTile = tester.widget<ListTile>(
      find.widgetWithText(ListTile, 'Search'),
    );
    searchTile.onTap!.call();
    searchTile.onTap!.call();
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/search');
    expect(searchNavigations, 1);
    expect(find.byType(Drawer), findsNothing);
  });

  testWidgets('legal links use the exact CraftSky URLs', (tester) async {
    final opened = <Uri>[];
    await _pumpShell(
      tester,
      const Size(500, 800),
      linkLauncher: (uri) async {
        opened.add(uri);
        return true;
      },
    );

    for (final label in ['Terms', 'Privacy']) {
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    expect(opened, [
      Uri.parse('https://craftsky.social/terms'),
      Uri.parse('https://craftsky.social/privacy'),
    ]);
    expect(find.byType(Drawer), findsNothing);
  });

  testWidgets('UIP-005 legal link tap targets are compact', (tester) async {
    await _pumpShell(tester, const Size(500, 800));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    for (final label in ['Terms', 'Privacy']) {
      expect(tester.getSize(find.widgetWithText(ListTile, label)).height, 40);
    }

    await _pumpShell(tester, const Size(1200, 900));

    for (final label in ['Terms', 'Privacy']) {
      expect(tester.getSize(find.widgetWithText(TextButton, label)).height, 40);
    }
  });

  testWidgets('UIP-007 menu uses compact Saved and Scheduled labels', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(500, 800));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    final drawer = find.byType(Drawer);
    expect(find.descendant(of: drawer, matching: find.text('Saved')), findsOne);
    expect(
      find.descendant(of: drawer, matching: find.text('Scheduled')),
      findsOne,
    );
    expect(
      find.descendant(of: drawer, matching: find.text('Saved posts')),
      findsNothing,
    );
    expect(
      find.descendant(of: drawer, matching: find.text('Scheduled posts')),
      findsNothing,
    );

    await _pumpShell(tester, const Size(1200, 800));

    final rail = find.byType(NavigationRail);
    expect(find.descendant(of: rail, matching: find.text('Saved')), findsOne);
    expect(
      find.descendant(of: rail, matching: find.text('Scheduled')),
      findsOne,
    );
  });

  for (final wide in [false, true]) {
    testWidgets('Android shows Feedback in the ${wide ? 'rail' : 'drawer'}', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        wide ? const Size(1200, 720) : const Size(500, 670),
        platform: TargetPlatform.android,
      );
      if (!wide) {
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
      }

      expect(find.byType(wide ? NavigationRail : Drawer), findsOneWidget);
      expect(find.text('Feedback'), findsOneWidget);
      await tester.tap(find.text('Feedback'));
      await tester.pumpAndSettle();
      expect(find.text('Report a child safety concern'), findsOneWidget);
    });
  }

  testWidgets('UIP-008 build version appears below Feedback', (tester) async {
    await _pumpShell(tester, const Size(500, 800));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    final drawer = find.byType(Drawer);
    final drawerVersion = find.descendant(
      of: drawer,
      matching: find.text('1.0.0 (1)'),
    );
    expect(drawerVersion, findsOneWidget);
    expect(
      tester.getTopLeft(drawerVersion).dy,
      greaterThan(
        tester
            .getBottomLeft(
              find.descendant(
                of: drawer,
                matching: find.widgetWithText(
                  OutlinedButton,
                  'Feedback',
                ),
              ),
            )
            .dy,
      ),
    );

    await _pumpShell(tester, const Size(1200, 900));

    final rail = find.byType(NavigationRail);
    final railSurface = find.ancestor(
      of: rail,
      matching: find.byWidgetPredicate(
        (widget) => widget is Material && widget.shape != null,
      ),
    );
    final railVersion = find.descendant(
      of: railSurface,
      matching: find.text('1.0.0 (1)'),
    );
    expect(railVersion, findsOneWidget);
    expect(
      tester.getTopLeft(railVersion).dy,
      greaterThan(
        tester
            .getBottomLeft(
              find.descendant(
                of: railSurface,
                matching: find.widgetWithText(
                  OutlinedButton,
                  'Feedback',
                ),
              ),
            )
            .dy,
      ),
    );
  });

  testWidgets('large shell rail exposes primary and utility destinations', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(1200, 900));

    expect(find.byType(NavigationRail), findsOneWidget);
    for (final label in [
      'Home',
      'Search',
      'Notifications',
      'Profile',
      'Saved',
      'Scheduled',
      'Drafts',
      'Settings',
      'Messages',
      'Terms',
      'Privacy',
      'Feedback',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('short rail hides utility footer and keeps routes reachable', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(1200, 600));

    expect(find.text('Feedback'), findsOneWidget);
    for (final label in [
      'Terms',
      'Privacy',
      '1.0.0 (1)',
    ]) {
      expect(find.text(label), findsNothing);
    }
    expect(find.text('New post'), findsOneWidget);
    await tester.ensureVisible(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);

    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();
    expect(find.text('Feedback'), findsOneWidget);
    await tester.ensureVisible(find.text('Messages'));
    await tester.pumpAndSettle();
    expect(find.text('Messages'), findsOneWidget);
    // The shorter route list leaves room for the footer at 800px.
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(find.text('Feedback'), findsOneWidget);
  });

  testWidgets('short drawer hides utility footer and keeps routes reachable', (
    tester,
  ) async {
    await _pumpShell(tester, const Size(500, 600));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(find.text('Feedback'), findsOneWidget);
    for (final label in [
      'Terms',
      'Privacy',
      '1.0.0 (1)',
    ]) {
      expect(find.text(label), findsNothing);
    }
    await tester.scrollUntilVisible(
      find.text('Settings'),
      100,
      scrollable: find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Settings'), findsOneWidget);

    tester.view.physicalSize = const Size(500, 800);
    await tester.pumpAndSettle();
    expect(find.text('Feedback'), findsOneWidget);
  });

  testWidgets('large rail keeps selection and opens Feedback destination', (
    tester,
  ) async {
    Uri? openedUri;
    var confirmationCalls = 0;
    final router = await _pumpShell(
      tester,
      const Size(1200, 900),
      linkLauncher: (uri) async {
        openedUri = uri;
        return true;
      },
      confirmOpenLink: (_, _) async {
        confirmationCalls++;
        return false;
      },
    );
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));

    expect(rail.destinations, hasLength(9));
    expect(rail.selectedIndex, 0);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byTooltip('Open navigation menu'), findsNothing);

    await tester.ensureVisible(find.text('Feedback'));
    await tester.tap(find.text('Feedback'));
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/feed');
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(openedUri, isNull);
    expect(find.text('Report a child safety concern'), findsOneWidget);
    expect(confirmationCalls, 0);
  });

  testWidgets('Feedback ignores the external-link confirmer', (tester) async {
    var launcherCalled = false;
    var confirmationCalls = 0;
    final router = await _pumpShell(
      tester,
      const Size(1200, 900),
      linkLauncher: (_) async {
        launcherCalled = true;
        return true;
      },
      confirmOpenLink: (_, _) async {
        confirmationCalls++;
        return false;
      },
    );

    await tester.ensureVisible(find.text('Feedback'));
    await tester.tap(find.text('Feedback'));
    await tester.pumpAndSettle();

    expect(launcherCalled, isFalse);
    await tester.tap(find.text('Report a bug or share feedback'));
    await tester.pumpAndSettle();
    expect(launcherCalled, isTrue);
    expect(confirmationCalls, 0);
    expect(router.state.matchedLocation, '/feed');
    expect(find.byType(NavigationRail), findsOneWidget);
  });

  testWidgets('UIP-020 large pages share a centered maximum content width', (
    tester,
  ) async {
    final router = await _pumpShell(tester, const Size(1600, 800));
    final content = find.byKey(const Key('large-shell-content'));

    expect(content, findsOneWidget);
    expect(tester.getRect(content).width, 800);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/settings');
    expect(tester.getRect(content).width, 800);
  });

  testWidgets(
    'UIP-022 / REG-001 desktop keeps fixed discovery width without cards',
    (
      tester,
    ) async {
      await _pumpShell(tester, const Size(1600, 800));

      final content = find.byKey(const Key('large-shell-content'));
      final divider = find.byKey(const Key('desktop-sidebar-divider'));
      final section = find.byKey(const Key('desktop-discovery-sidebar'));

      expect(divider, findsOneWidget);
      expect(section, findsOneWidget);
      final spacing = Theme.of(tester.element(section))
          .extension<SpacingTheme>()!;
      expect(tester.getSize(section), Size(300 + spacing.sp5 * 2, 800));
      expect(
        tester.getRect(section).left,
        greaterThan(tester.getRect(content).right),
      );
      expect(tester.getSize(divider), const Size(1.5, 800));
      expect(
        tester.getRect(divider).left,
        greaterThanOrEqualTo(tester.getRect(content).right),
      );
      expect(
        tester.getRect(divider).right,
        lessThanOrEqualTo(tester.getRect(section).left),
      );
      expect(
        find.descendant(of: section, matching: find.byType(CraftskyCard)),
        findsNothing,
      );

      await _pumpShell(tester, const Size(1200, 800));

      expect(divider, findsNothing);
      expect(section, findsNothing);
    },
  );

  testWidgets('CORR-006 resizing an open drawer leaves one clean rail', (
    tester,
  ) async {
    final router = await _pumpShell(tester, const Size(500, 800));
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);

    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/feed');
    expect(find.byType(Drawer), findsNothing);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, '/search');
  });

  testWidgets('CORR-006 RTL drawer opens from the logical start edge', (
    tester,
  ) async {
    await _pumpShell(
      tester,
      const Size(500, 800),
      textDirection: TextDirection.rtl,
    );

    await tester.dragFrom(const Offset(499, 400), const Offset(-320, 0));
    await tester.pumpAndSettle();

    final drawer = find.byType(Drawer);
    expect(drawer, findsOneWidget);
    expect(tester.getTopRight(drawer).dx, closeTo(500, 1));
  });

  testWidgets(
    'CORR-006 drawer remains reachable at large text and low height',
    (tester) async {
      await _pumpShell(
        tester,
        const Size(500, 350),
        textScaler: const TextScaler.linear(2),
      );
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Settings'),
        100,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Terms'), findsNothing);
      expect(find.text('Privacy'), findsNothing);
      expect(find.text('Feedback'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('CORR-006 rail remains scrollable at large text and low height', (
    tester,
  ) async {
    final router = await _pumpShell(
      tester,
      const Size(1200, 500),
      textScaler: const TextScaler.linear(2),
    );

    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, '/settings');
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final throws in [false, true]) {
    testWidgets(
      'CORR-006 legal launch ${throws ? 'throw' : 'false'} reports safely',
      (tester) async {
        final messenger = RecordingMessenger();
        final router = await _pumpShell(
          tester,
          const Size(500, 800),
          messenger: messenger,
          linkLauncher: (_) async {
            if (throws) throw StateError('platform detail');
            return false;
          },
        );
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ListTile, 'Terms'));
        await tester.pumpAndSettle();

        expect(router.state.matchedLocation, '/feed');
        expect(find.byType(Drawer), findsNothing);
        expect(messenger.calls, [('error', "Couldn't open that link.", null)]);
      },
    );
  }
}

Future<GoRouter> _pumpShell(
  WidgetTester tester,
  Size size, {
  ExternalLinkLauncher? linkLauncher,
  ExternalLinkConfirmer? confirmOpenLink,
  ValueChanged<String>? onRedirect,
  TextDirection? textDirection,
  TextScaler? textScaler,
  RecordingMessenger? messenger,
  ThemeMode themeMode = ThemeMode.light,
  TargetPlatform platform = TargetPlatform.iOS,
  String initialLocation = '/feed',
  bool wrapInAuthenticatedShell = false,
  VoidCallback? onFeedLoad,
  ChatRepository? chatRepository,
  VoidCallback? onSubscriptionAccess,
}) async {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final router = GoRouter(
    initialLocation: initialLocation,
    redirect: (context, state) {
      onRedirect?.call(state.matchedLocation);
      return null;
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          final shell = AppShell(
            navigationShell: navigationShell,
            linkLauncher: linkLauncher ?? (_) async => true,
            confirmOpenLink: confirmOpenLink ?? ((_, _) async => true),
            buildVersionLabel: '1.0.0 (1)',
          );
          final surface = wrapInAuthenticatedShell
              ? AuthenticatedShell(child: shell)
              : shell;
          return chatRepository == null
              ? surface
              : ChatSessionScope(child: surface);
        },
        branches: [
          for (final path in [
            '/feed',
            '/search',
            '/messages',
            '/notifications',
            '/profile',
            '/saved',
            '/scheduled',
            '/drafts',
            '/settings',
          ])
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: path,
                  builder: (context, state) =>
                      path == '/feed' && onFeedLoad != null
                      ? const FeedPage()
                      : Scaffold(
                          appBar: AppBar(leading: const AppShellDrawerButton()),
                          body: Text(path),
                        ),
                  routes: [
                    if (path == '/settings')
                      GoRoute(
                        path: 'about',
                        builder: (_, _) => const Scaffold(body: Text('About')),
                      ),
                  ],
                ),
                if (path == '/feed')
                  GoRoute(
                    path: '/projects',
                    builder: (_, _) => const Scaffold(body: Text('/projects')),
                  ),
              ],
            ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (chatRepository != null || onSubscriptionAccess != null)
          secureSessionRegistryStorageProvider.overrideWithValue(
            _ChatStorage(),
          ),
        if (onSubscriptionAccess != null)
          subscriptionAccessProvider.overrideWith((ref, lease) async {
            onSubscriptionAccess();
            return SubscriptionAccess(
              did: lease.account.did,
              effectiveTier: SubscriptionTier.free,
              givesAccess: false,
            );
          }),
        if (chatRepository != null) ...[
          accountChatRepositoryProvider.overrideWith(
            (ref, account) async => chatRepository,
          ),
        ],
        if (onFeedLoad != null) ...[
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onListTimeline: ({cursor, limit}) async {
                onFeedLoad();
                return TimelinePage(
                  items: [
                    for (var i = 0; i < 20; i++)
                      TimelineItem(
                        itemKey: 'post:$i',
                        post: Post(
                          uri:
                              'at://did:plc:alice/social.craftsky.feed.post/post$i',
                          cid: 'bafypost',
                          rkey: 'post$i',
                          text: 'Post $i',
                          tags: const [],
                          createdAt: DateTime.utc(2026),
                          indexedAt: DateTime.utc(2026),
                          author: PostAuthor(
                            did: 'did:plc:alice',
                            handle: 'alice.test',
                          ),
                          likeCount: 0,
                          repostCount: 0,
                          replyCount: 0,
                          viewerHasLiked: false,
                          viewerHasReposted: false,
                          viewerHasSaved: false,
                          sponsored: false,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
        notificationNewnessRepositoryProvider.overrideWithValue(
          const _ZeroNewnessRepository(),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.lightThemeData.copyWith(platform: platform),
        darkTheme: AppTheme.darkThemeData.copyWith(platform: platform),
        themeMode: themeMode,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) {
          Widget result = FormFactorWidget(child: child!);
          if (textDirection != null) {
            result = Directionality(
              textDirection: textDirection,
              child: result,
            );
          }
          if (textScaler != null) {
            result = MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: textScaler),
              child: result,
            );
          }
          return MessengerScope(
            messenger: messenger ?? RecordingMessenger(),
            child: result,
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

final class _ZeroNewnessRepository implements NotificationNewnessRepository {
  const new();

  @override
  Future<int> count() async => 0;

  @override
  Future<void> markSeen() async {}
}

class _ChatStorage implements SessionRegistryStorage {
  SessionRegistry value = SessionRegistry.empty().upsertAndActivate(
    token: 'synthetic',
    did: 'did:plc:owner',
    handle: 'owner.test',
  );
  @override
  Future<SessionRegistry> read() async => value;
  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}

class _ChatRepository implements ChatRepository {
  int accepted = 0;
  int revision = 1;
  int listCalls = 0;
  @override
  Future<ChatStatus> status() async => ChatStatus.fromMap(const {
    'enabled': true,
    'pushEnabled': true,
    'generation': 1,
    'state': 'ready',
    'capabilities': {
      'canRead': true,
      'canSend': true,
      'canReport': true,
      'canSetPolicy': true,
    },
  });
  @override
  Future<ChatUnreadCounts> unreadCounts() async =>
      ChatUnreadCounts.fromMap({'accepted': accepted, 'requests': 17});
  @override
  Future<ChatSyncSnapshot> heartbeat(
    ChatView view, {
    ChatConversationId? conversationId,
    int? knownRevision,
  }) async =>
      ChatSyncSnapshot.fromMap({'revision': revision, 'state': 'ready'});
  @override
  Future<ChatConversationPage> conversations({
    required ChatBucket bucket,
    ChatCursor? cursor,
    int limit = 50,
  }) async {
    listCalls++;
    return ChatConversationPage(items: const []);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
