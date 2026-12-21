import 'dart:async';

import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/diagnostic_outcome.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

List<DeviceOrientation> nativeVideoFullscreenOrientations({
  required bool isPortraitVideo,
}) => isPortraitVideo
    ? const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]
    : const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ];

List<DeviceOrientation> nativeVideoRestoreOrientations(
  Orientation orientation,
) => orientation == Orientation.portrait
    ? const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]
    : const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ];

class NativeVideoTapSurface extends StatelessWidget {
  const new({
    required this.onTap,
    required this.child,
    super.key,
  });

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onTap: onTap,
    child: child,
  );
}

class NativeVideoControlsVisibility extends StatefulWidget {
  const new({
    required this.controls,
    this.hideAfter = const Duration(seconds: 3),
    this.completed = false,
    super.key,
  });

  final Widget controls;
  final Duration hideAfter;
  final bool completed;

  @override
  State<NativeVideoControlsVisibility> createState() =>
      _NativeVideoControlsVisibilityState();
}

class _NativeVideoControlsVisibilityState
    extends State<NativeVideoControlsVisibility> {
  Timer? _hideTimer;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _restartTimer();
  }

  @override
  void didUpdateWidget(NativeVideoControlsVisibility oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.completed != oldWidget.completed) _visible = true;
    if (widget.hideAfter != oldWidget.hideAfter ||
        widget.completed != oldWidget.completed) {
      _restartTimer();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _restartTimer() {
    _hideTimer?.cancel();
    if (widget.completed) return;
    _hideTimer = Timer(widget.hideAfter, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  void _showControls() {
    if (!_visible) setState(() => _visible = true);
    _restartTimer();
  }

  void _toggleControls() {
    if (widget.completed) return;
    _hideTimer?.cancel();
    setState(() => _visible = !_visible);
    if (_visible) _restartTimer();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (_) => _showControls(),
    child: Stack(
      fit: StackFit.expand,
      children: [
        NativeVideoTapSurface(
          key: const Key('native-video-tap-surface'),
          onTap: _toggleControls,
          child: const SizedBox.expand(),
        ),
        AnimatedOpacity(
          key: const Key('native-video-controls-opacity'),
          opacity: _visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: IgnorePointer(
            ignoring: !_visible,
            child: ExcludeSemantics(
              excluding: !_visible,
              child: Listener(
                onPointerDown: (_) => _showControls(),
                onPointerMove: (_) => _showControls(),
                child: widget.controls,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

TextStyle nativeVideoTimestampStyle(TextStyle? base) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: 'monospace',
      fontFeatures: const [FontFeature.tabularFigures()],
    );

class NativeVideoControlLayout extends StatefulWidget {
  const new({
    required this.playing,
    required this.completed,
    required this.position,
    required this.duration,
    required this.muted,
    required this.fullscreen,
    required this.onPlayPause,
    required this.onSeek,
    required this.onMute,
    required this.onFullscreen,
    super.key,
  });

  final bool playing;
  final bool completed;
  final Duration position;
  final Duration duration;
  final bool muted;
  final bool fullscreen;
  final VoidCallback onPlayPause;
  final ValueChanged<double> onSeek;
  final VoidCallback onMute;
  final VoidCallback onFullscreen;

  @override
  State<NativeVideoControlLayout> createState() =>
      _NativeVideoControlLayoutState();
}

class _NativeVideoControlLayoutState extends State<NativeVideoControlLayout> {
  double? _preview;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final max = widget.duration.inMilliseconds.toDouble().clamp(
      1.0,
      double.infinity,
    );
    final value = (_preview ?? widget.position.inMilliseconds.toDouble()).clamp(
      0.0,
      max,
    );
    final playTooltip = widget.completed
        ? l10n.nativeVideoReplay
        : widget.playing
        ? l10n.nativeVideoPause
        : l10n.nativeVideoPlay;
    final controlBar = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black87],
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: playTooltip,
            color: Colors.white,
            onPressed: widget.onPlayPause,
            icon: Icon(
              widget.completed
                  ? Icons.replay
                  : widget.playing
                  ? Icons.pause
                  : Icons.play_arrow,
            ),
          ),
          Text(
            '${_formatVideoTime(Duration(milliseconds: value.round()))} / ${_formatVideoTime(widget.duration)}',
            style: nativeVideoTimestampStyle(
              Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: Colors.white),
            ),
          ),
          Expanded(
            child: Slider(
              value: value,
              max: max,
              onChanged: (next) => setState(() => _preview = next),
              onChangeEnd: (next) {
                setState(() => _preview = null);
                widget.onSeek(next);
              },
            ),
          ),
          IconButton(
            tooltip: widget.muted
                ? l10n.nativeVideoUnmute
                : l10n.nativeVideoMute,
            color: Colors.white,
            onPressed: widget.onMute,
            icon: Icon(widget.muted ? Icons.volume_off : Icons.volume_up),
          ),
          IconButton(
            tooltip: widget.fullscreen
                ? l10n.nativeVideoExitFullscreen
                : l10n.nativeVideoEnterFullscreen,
            color: Colors.white,
            onPressed: widget.onFullscreen,
            icon: Icon(
              widget.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
            ),
          ),
        ],
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: NativeVideoControlsVisibility(
        completed: widget.completed,
        controls: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: IconButton.filledTonal(
                tooltip: playTooltip,
                onPressed: widget.onPlayPause,
                icon: Icon(
                  widget.completed
                      ? Icons.replay
                      : widget.playing
                      ? Icons.pause
                      : Icons.play_arrow,
                ),
              ),
            ),
            PositionedDirectional(
              start: 0,
              end: 0,
              bottom: 0,
              child: widget.fullscreen
                  ? SafeArea(top: false, child: controlBar)
                  : controlBar,
            ),
          ],
        ),
      ),
    );
  }
}

String _formatVideoTime(Duration value) {
  final minutes = value.inMinutes;
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

final class NativeVideoCaptionTrack {
  const new({
    required this.language,
    required this.label,
    required this.uri,
  });

  final String language;
  final String label;
  final Uri uri;
}

abstract interface class NativeVideoAdapter {
  Future<void> open(Uri playlist, {required bool play});
  Future<void> pause();
  Future<void> setMuted({required bool muted});
  Future<void> selectCaption(NativeVideoCaptionTrack? track);
  Future<void> dispose();
}

abstract interface class NativeVideoViewAdapter implements NativeVideoAdapter {
  Stream<Object> get playbackErrors;
  Stream<bool> get playbackReadyChanges;
  Stream<bool> get playingChanges;
  Widget buildView({required double aspectRatio});
}

abstract interface class NativeVideoFullscreenAdapter
    implements NativeVideoAdapter {
  bool get isFullscreen;
}

final nativeVideoPlaybackCoordinator = NativeVideoPlaybackCoordinator();

final class NativeVideoPlaybackCoordinator {
  NativeVideoController? _active;

  Future<void> activate(NativeVideoController controller) async {
    final previous = _active;
    _active = controller;
    if (previous != null && !identical(previous, controller)) {
      await previous.pauseForCompetingPlayback();
    }
  }

  void release(NativeVideoController controller) {
    if (identical(_active, controller)) _active = null;
  }
}

final class NativeVideoController {
  new(
    this._adapter, {
    NativeVideoPlaybackCoordinator? playbackCoordinator,
  }) : _playbackCoordinator =
           playbackCoordinator ?? nativeVideoPlaybackCoordinator;

  final NativeVideoAdapter _adapter;
  final NativeVideoPlaybackCoordinator _playbackCoordinator;
  bool _disposed = false;
  Future<void>? _disposal;

  Future<void> open(Uri playlist, {bool play = false}) async {
    if (_disposed) return;
    await _adapter.setMuted(muted: false);
    if (_disposed) return;
    await _adapter.open(playlist, play: play);
  }

  Future<void> selectCaption(NativeVideoCaptionTrack? track) async {
    if (_disposed) return;
    await _adapter.selectCaption(track);
  }

  Future<void> didStartPlayback() async {
    if (_disposed) return;
    await _playbackCoordinator.activate(this);
  }

  Future<void> pauseForCompetingPlayback() async {
    if (_disposed) return;
    await _adapter.pause();
  }

  Future<void> setVisible({required bool visible}) async {
    if (_disposed) return;
    // Fullscreen covers the inline view without hiding the shared player.
    if (_adapter case NativeVideoFullscreenAdapter(isFullscreen: true)) return;
    if (!visible) {
      _playbackCoordinator.release(this);
      await _adapter.pause();
    }
  }

  Future<void> didEnterBackground() async {
    if (_disposed) return;
    _playbackCoordinator.release(this);
    await _adapter.pause();
  }

  Future<void> dispose() {
    // Visibility notifications may arrive after the widget has been removed.
    // Reject further operations before asynchronous native teardown starts.
    _disposed = true;
    _playbackCoordinator.release(this);
    return _disposal ??= Future<void>.sync(_adapter.dispose);
  }
}

Future<void> reportNativeVideoFullscreenFailure(
  Object error,
  StackTrace stackTrace, {
  required ErrorReporter reporter,
  required String stage,
}) async {
  final context = ReportContext(
    feature: 'Video',
    operation: 'video.fullscreen',
    classification: 'video.fullscreen.failed',
    safeDiagnostics: {'failureStage': stage},
  );
  final message = DiagnosticMessage(
    'Video fullscreen failed',
    context: context,
  );
  if (isExpectedDiagnostic(error, context)) {
    Logger('NativeVideoPlayer').warning(message, error, stackTrace);
    return;
  }
  Logger('NativeVideoPlayer').severe(message, error, stackTrace);
  await GuardedErrorReporter(reporter).captureException(
    error,
    stackTrace: stackTrace,
    context: context,
  );
}
