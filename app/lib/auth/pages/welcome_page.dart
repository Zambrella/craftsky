import 'dart:async';

import 'package:craftsky_app/auth/models/auth_error.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/widgets/handle_typeahead_field.dart';
import 'package:craftsky_app/keys.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/widgets/action_progress.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_divider.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _WelcomeAction { signIn, register }

class WelcomePage extends ConsumerStatefulWidget {
  const new({
    this.linkLauncher = launchExternalLink,
    this.onExplore,
    this.embedded = false,
    this.onStartAuth,
    super.key,
  });

  final bool embedded;
  final VoidCallback? onExplore;
  final VoidCallback? onStartAuth;

  final ExternalLinkLauncher linkLauncher;

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  static final Uri _termsUri = Uri.parse('https://craftsky.social/terms');
  static final Uri _privacyUri = Uri.parse('https://craftsky.social/privacy');

  _WelcomeAction? _pendingAction;
  String? _authError;
  final GlobalKey _authErrorKey = GlobalKey();

  final _handleController = TextEditingController();
  final GlobalKey _signInFormKey = GlobalKey();
  bool _handleFocused = false;
  double? _lastViewportHeight;

  void _revealSignInForm() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final formContext = _signInFormKey.currentContext;
      if (!_handleFocused || formContext == null) return;
      Scrollable.ensureVisible(
        formContext,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  void dispose() {
    _handleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.listen(authControllerProvider, (previous, next) {
      if (previous case AsyncLoading()) {
        if (next case AsyncError(:final error)) {
          final message = _messageFor(l10n, error);
          if (!widget.embedded) {
            context.showError(message);
          } else if (_pendingAction != null) {
            setState(() => _authError = message);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final errorContext = _authErrorKey.currentContext;
              if (errorContext != null) {
                Scrollable.ensureVisible(
                  errorContext,
                  alignmentPolicy:
                      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                );
              }
            });
          }
        }
      }
    });
    final spacing =
        Theme.of(context).extension<SpacingTheme>() ?? const SpacingTheme();
    final radius =
        Theme.of(context).extension<RadiusTheme>() ?? const RadiusTheme();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final shadows = theme.extension<BrandShadowTheme>()!;
    final busy = ref.watch(authControllerProvider) is AsyncLoading;
    final authError = _authError;
    final errorNotice = authError == null
        ? null
        : Padding(
            key: _authErrorKey,
            padding: EdgeInsets.only(top: spacing.sp2),
            child: Semantics(
              liveRegion: true,
              child: Text(
                authError,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
              ),
            ),
          );

    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.welcomeJoinTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.displaySmall,
        ),
        SizedBox(height: spacing.sp2),
        Text(
          l10n.welcomeSubtitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        SizedBox(height: spacing.sp5),
        ChunkyButton(
          onPressed: busy ? null : _startRegistration,
          child: ActionProgress(
            isLoading: busy && _pendingAction == _WelcomeAction.register,
            child: Text(l10n.welcomeRegisterAction),
          ),
        ),
        if (_pendingAction == _WelcomeAction.register && errorNotice != null)
          errorNotice,
        SizedBox(height: spacing.sp2),
        Text(
          l10n.welcomeRegistrationHandoff,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        SizedBox(height: spacing.sp5),
        _OrDivider(label: l10n.welcomeOr),
        SizedBox(height: spacing.sp5),
        Column(
          key: _signInFormKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Focus(
              canRequestFocus: false,
              onFocusChange: (focused) {
                _handleFocused = focused;
                if (focused) _revealSignInForm();
              },
              child: HandleTypeaheadField(
                key: keys.auth.handle,
                hintText: 'your-handle.bsky.social',
                controller: _handleController,
                enabled: !busy,
                onSubmitted: (_) => _signIn(),
              ),
            ),
            SizedBox(height: spacing.sp4),
            ChunkyButton(
              key: keys.auth.signIn,
              variant: ChunkyButtonVariant.secondary,
              onPressed: busy ? null : _signIn,
              child: ActionProgress(
                isLoading: busy && _pendingAction == _WelcomeAction.signIn,
                child: Text(l10n.welcomeSignInAction),
              ),
            ),
          ],
        ),
        if (_pendingAction == _WelcomeAction.signIn && errorNotice != null)
          errorNotice,
        SizedBox(height: spacing.sp5),
        _AtmosphereExplainer(l10n: l10n),
        if (widget.onExplore != null) ...[
          SizedBox(height: spacing.sp3),
          TextButton(
            onPressed: busy ? null : widget.onExplore,
            child: const Text('Explore CraftSky'),
          ),
        ],
        SizedBox(height: spacing.sp5),
        _LegalLinks(
          l10n: l10n,
          onTerms: () => _openLink(_termsUri),
          onPrivacy: () => _openLink(_privacyUri),
        ),
      ],
    );
    final content = Stack(
      children: [
        const Positioned.fill(child: _CraftScaffoldBackground()),
        SafeArea(
          top: !widget.embedded,
          bottom: !widget.embedded,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final previousHeight = _lastViewportHeight;
              _lastViewportHeight = constraints.maxHeight;
              // The keyboard can shrink the Scaffold or dialog across
              // several frames after the handle first gains focus.
              if (_handleFocused &&
                  previousHeight != null &&
                  constraints.maxHeight < previousHeight) {
                _revealSignInForm();
              }
              final contentPadding = EdgeInsets.symmetric(
                horizontal: constraints.maxWidth < 420
                    ? spacing.sp4
                    : spacing.sp6,
                vertical: spacing.sp6,
              );
              final card = Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 560),
                padding: widget.embedded ? null : contentPadding,
                decoration: BoxDecoration(
                  color: swatches.paper2,
                  border: Border.all(color: colors.onSurface, width: 1.5),
                  borderRadius: BorderRadius.circular(radius.r3),
                  boxShadow: shadows.drop,
                ),
                child: widget.embedded
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(radius.r3 - 1.5),
                        child: SingleChildScrollView(
                          padding: contentPadding,
                          child: form,
                        ),
                      )
                    : form,
              );
              if (widget.embedded) {
                return Padding(
                  padding: EdgeInsets.all(spacing.sp4),
                  child: Center(child: card),
                );
              }
              return SingleChildScrollView(
                padding: EdgeInsets.all(spacing.sp4),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - spacing.sp4 * 2,
                  ),
                  child: Center(child: card),
                ),
              );
            },
          ),
        ),
      ],
    );
    return widget.embedded
        ? Material(type: MaterialType.transparency, child: content)
        : Scaffold(body: content);
  }

  void _signIn() {
    if (ref.read(authControllerProvider).isLoading) return;
    widget.onStartAuth?.call();
    setState(() {
      _authError = null;
      _pendingAction = _WelcomeAction.signIn;
    });
    unawaited(
      ref
          .read(authControllerProvider.notifier)
          .signIn(handle: _handleController.text),
    );
  }

  void _startRegistration() {
    if (ref.read(authControllerProvider).isLoading) return;
    widget.onStartAuth?.call();
    setState(() {
      _authError = null;
      _pendingAction = _WelcomeAction.register;
    });
    unawaited(ref.read(authControllerProvider.notifier).startRegistration());
  }

  Future<void> _openLink(Uri uri) async {
    var opened = false;
    try {
      opened = await widget.linkLauncher(uri);
    } on Object {
      // Platform link handlers can fail by returning false or by throwing.
    }
    if (!mounted || opened) return;
    context.showError(AppLocalizations.of(context).navigationLinkOpenError);
  }

  String _messageFor(AppLocalizations l10n, Object? error) => switch (error) {
    RegistrationStartFailure(:final outcome) => _messageFor(l10n, outcome),
    HandleRequired() => l10n.signInHandleRequiredError,
    InvalidHandle() => l10n.signInInvalidHandleError,
    ServerUnavailable() => l10n.signInServerUnavailableError,
    BrowserLaunchFailed() => l10n.signInBrowserLaunchError,
    RegistrationFailure.canceled => l10n.authRegistrationCanceledError,
    RegistrationFailure.providerUnavailable =>
      l10n.authRegistrationProviderUnavailableError,
    RegistrationFailure.registrationIncomplete =>
      l10n.authRegistrationIncompleteError,
    AccountLimitReached() => l10n.accountSwitcherMaximum,
    _ => l10n.signInGenericError,
  };
}

class _CraftScaffoldBackground extends StatelessWidget {
  const new();

  static const List<({Alignment alignment, double angle, String craft})>
  _icons = [
    (craft: 'knitting', alignment: Alignment(-0.92, -0.88), angle: -0.18),
    (craft: 'crochet', alignment: Alignment(0.94, -0.52), angle: 0.16),
    (craft: 'sewing', alignment: Alignment(-0.96, 0.02), angle: 0.22),
    (craft: 'embroidery', alignment: Alignment(0.92, 0.54), angle: -0.14),
    (craft: 'quilting', alignment: Alignment(-0.72, 0.94), angle: 0.12),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IgnorePointer(
      key: const Key('welcome-craft-background'),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final iconSize = (constraints.biggest.shortestSide * 0.2).clamp(
              76.0,
              152.0,
            );
            final color = theme.colorScheme.primary.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.11 : 0.075,
            );
            return RepaintBoundary(
              child: Stack(
                children: [
                  for (final icon in _icons)
                    Align(
                      alignment: icon.alignment,
                      child: Transform.rotate(
                        angle: icon.angle,
                        child: CraftIcon(
                          craft: icon.craft,
                          size: iconSize,
                          color: color,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const new({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final spacing = Theme.of(context).extension<SpacingTheme>()!;
    return Row(
      children: [
        const Expanded(child: CraftskyDivider()),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: spacing.sp3),
          child: Text(label, style: Theme.of(context).textTheme.labelSmall),
        ),
        const Expanded(child: CraftskyDivider()),
      ],
    );
  }
}

class _AtmosphereExplainer extends StatelessWidget {
  const new({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    return ExpansionTile(
      key: const Key('atmosphere-explainer'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text(
        l10n.welcomeAtmosphereTitle,
        style: theme.textTheme.titleSmall,
      ),
      children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.all(spacing.sp4),
          color: swatches.paper3,
          child: Text(
            l10n.welcomeAtmosphereBody,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

class _LegalLinks extends StatefulWidget {
  const new({
    required this.l10n,
    required this.onTerms,
    required this.onPrivacy,
  });

  final AppLocalizations l10n;
  final VoidCallback onTerms;
  final VoidCallback onPrivacy;

  @override
  State<_LegalLinks> createState() => _LegalLinksState();
}

class _LegalLinksState extends State<_LegalLinks> {
  late final TapGestureRecognizer _termsRecognizer;
  late final TapGestureRecognizer _privacyRecognizer;

  @override
  void initState() {
    super.initState();
    _termsRecognizer = TapGestureRecognizer()..onTap = widget.onTerms;
    _privacyRecognizer = TapGestureRecognizer()..onTap = widget.onPrivacy;
  }

  @override
  void didUpdateWidget(covariant _LegalLinks oldWidget) {
    super.didUpdateWidget(oldWidget);
    _termsRecognizer.onTap = widget.onTerms;
    _privacyRecognizer.onTap = widget.onPrivacy;
  }

  @override
  void dispose() {
    _termsRecognizer.dispose();
    _privacyRecognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    final linkStyle = style?.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: theme.colorScheme.primary,
    );
    return Text.rich(
      key: const Key('legal-links'),
      TextSpan(
        style: style,
        children: [
          TextSpan(text: '${widget.l10n.welcomeLegalPrefix} '),
          TextSpan(
            text: widget.l10n.navigationTerms,
            style: linkStyle,
            recognizer: _termsRecognizer,
          ),
          TextSpan(text: ' ${widget.l10n.welcomeLegalAnd} '),
          TextSpan(
            text: widget.l10n.welcomePrivacyAction,
            style: linkStyle,
            recognizer: _privacyRecognizer,
          ),
          const TextSpan(text: '.'),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
