import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:craftsky_app/feed/widgets/native_video_controller.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

final _webVttCueTiming = RegExp(
  r'^((?:\d{2,}:)?\d{2}:\d{2}\.\d{3})[ \t]+-->[ \t]+'
  r'((?:\d{2,}:)?\d{2}:\d{2}\.\d{3})([ \t]+|$)',
  multiLine: true,
);

/// Plays published videos and composer previews on Android and iOS.
final class VideoPlayerAdapter
    implements NativeVideoViewAdapter, NativeVideoFullscreenAdapter {
  new({required this._reporter});

  final ErrorReporter _reporter;
  final _errors = StreamController<Object>.broadcast();
  final _ready = StreamController<bool>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  _PlaybackController? _player;
  Future<void>? _initialization;
  int _captionSelection = 0;
  bool _initialized = false;
  bool _disposed = false;
  bool _muted = false;
  bool _paused = false;
  bool _isFullscreen = false;
  bool _wasPlaying = false;
  bool _reportedError = false;
  bool _replaying = false;

  @override
  Stream<Object> get playbackErrors => _errors.stream;

  @override
  Stream<bool> get playbackReadyChanges => _ready.stream;

  @override
  Stream<bool> get playingChanges => _playing.stream;

  @override
  bool get isFullscreen => _isFullscreen;

  @override
  Future<void> open(Uri playlist, {required bool play}) async {
    if (_disposed) return;
    final player = switch (playlist.scheme) {
      'https' => _PlaybackController.networkUrl(playlist),
      'content' => _PlaybackController.contentUri(playlist),
      'file' => _PlaybackController.file(File.fromUri(playlist)),
      _ => throw DiagnosticStateError('Unsupported native video source'),
    };
    _player = player;
    final initialization = player.initialize();
    _initialization = initialization;
    await initialization;
    if (_disposed) return;
    _initialized = true;
    player.addListener(_onValueChanged);
    await player.setVolume(_muted ? 0 : 1);
    if (_disposed) return;
    _ready.add(true);
    if (!play) return;
    // The ready event replaces the poster with the texture on the next frame.
    await WidgetsBinding.instance.endOfFrame;
    if (!_disposed && !_paused && !player.value.hasError) {
      await player.play();
    }
  }

  void _onValueChanged() {
    final value = _player!.value;
    if (value.isPlaying != _wasPlaying) {
      _wasPlaying = value.isPlaying;
      _playing.add(value.isPlaying);
    }
    if (value.hasError && !_reportedError) {
      _reportedError = true;
      _errors.add(DiagnosticStateError('Native video playback failed'));
    }
  }

  @override
  Future<void> pause() async {
    _paused = true;
    if (_initialized) await _player?.pause();
  }

  Future<void> _togglePlayback(_PlaybackController player) async {
    if (_disposed || _replaying) return;
    if (player.value.isCompleted) {
      _paused = false;
      _replaying = true;
      try {
        await player.lastPause;
        if (_disposed || _paused) return;
        await player.seekFromControls(Duration.zero);
        if (!_disposed && !_paused) await player.play();
      } finally {
        _replaying = false;
      }
    } else if (player.value.isPlaying) {
      await pause();
    } else {
      _paused = false;
      await player.play();
    }
  }

  @override
  Future<void> setMuted({required bool muted}) async {
    _muted = muted;
    if (_initialized) await _player?.setVolume(muted ? 0 : 1);
  }

  @override
  Future<void> selectCaption(NativeVideoCaptionTrack? track) async {
    final player = _player;
    final initialization = _initialization;
    if (_disposed || player == null || initialization == null) return;
    final selection = ++_captionSelection;

    try {
      await initialization;
    } on Object {
      // Playback initialization reports its own failure.
      return;
    }
    if (_disposed || selection != _captionSelection) return;

    try {
      final captions = track == null ? null : await _readCaption(track.uri);
      if (_disposed || selection != _captionSelection) return;
      await player.setClosedCaptionFile(
        captions == null ? null : Future.syncValue(captions),
      );
    } on Object {
      if (!_disposed && selection == _captionSelection) rethrow;
    }
  }

  Future<WebVTTCaptionFile> _readCaption(Uri uri) async {
    final data = await File.fromUri(uri).readAsString();
    // The plugin expects single spaces in cue timings. Leave cue text and
    // settings intact while normalizing the timing separators.
    return WebVTTCaptionFile(
      data.replaceAllMapped(_webVttCueTiming, (timing) {
        final separator = timing[3]!.isEmpty ? '' : ' ';
        return '${timing[1]} --> ${timing[2]}$separator';
      }),
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final player = _player;
    player?.removeListener(_onValueChanged);
    try {
      await player?.dispose();
    } finally {
      unawaited(_errors.close());
      unawaited(_ready.close());
      unawaited(_playing.close());
    }
  }

  @override
  Widget buildView({required double aspectRatio}) {
    final player = _player;
    if (player == null || !_initialized) return const SizedBox.expand();
    return _buildSurface(player, fullscreen: false);
  }

  Widget _buildSurface(
    _PlaybackController player, {
    required bool fullscreen,
  }) => ValueListenableBuilder<VideoPlayerValue>(
    valueListenable: player,
    builder: (context, value, video) => ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AspectRatio(aspectRatio: value.aspectRatio, child: video),
          ),
          if (value.caption.text.isNotEmpty)
            PositionedDirectional(
              start: 12,
              end: 12,
              bottom: 32,
              child: SafeArea(
                top: false,
                child: IgnorePointer(
                  child: ClosedCaption(
                    text: value.caption.text,
                    textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          NativeVideoControlLayout(
            playing: value.isPlaying,
            completed: value.isCompleted,
            position: value.position,
            duration: value.duration,
            muted: value.volume == 0,
            fullscreen: fullscreen,
            onPlayPause: () => unawaited(_togglePlayback(player)),
            onSeek: (position) => unawaited(
              player.seekFromControls(
                Duration(
                  milliseconds: math.min(
                    position.round(),
                    value.duration.inMilliseconds,
                  ),
                ),
              ),
            ),
            onMute: () => unawaited(setMuted(muted: value.volume != 0)),
            onFullscreen: () {
              if (fullscreen) {
                Navigator.of(context).pop();
              } else {
                unawaited(_showFullscreen(context, player, value.aspectRatio));
              }
            },
          ),
        ],
      ),
    ),
    child: VideoPlayer(player),
  );

  Future<void> _showFullscreen(
    BuildContext context,
    _PlaybackController player,
    double aspectRatio,
  ) async {
    if (_isFullscreen) return;
    _isFullscreen = true;
    final navigator = Navigator.of(context, rootNavigator: true);
    final previousOrientation = defaultTargetPlatform == TargetPlatform.iOS
        ? MediaQuery.orientationOf(context)
        : null;
    try {
      await Future.wait([
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
        SystemChrome.setPreferredOrientations(
          nativeVideoFullscreenOrientations(isPortraitVideo: aspectRatio < 1),
        ),
      ]);
      if (_disposed || !navigator.mounted) return;
      await navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => _buildSurface(player, fullscreen: true),
        ),
      );
    } on Object catch (error, stackTrace) {
      unawaited(
        reportNativeVideoFullscreenFailure(
          error,
          stackTrace,
          reporter: _reporter,
          stage: 'fullscreen_enter',
        ),
      );
    } finally {
      _isFullscreen = false;
      try {
        await Future.wait([
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
          SystemChrome.setPreferredOrientations(
            previousOrientation == null
                ? const []
                : nativeVideoRestoreOrientations(previousOrientation),
          ),
        ]);
        if (previousOrientation != null) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await SystemChrome.setPreferredOrientations(const []);
        }
      } on Object catch (error, stackTrace) {
        unawaited(
          reportNativeVideoFullscreenFailure(
            error,
            stackTrace,
            reporter: _reporter,
            stage: 'fullscreen_exit',
          ),
        );
      }
    }
  }
}

final class _PlaybackController extends VideoPlayerController {
  new networkUrl(super.url) : super.networkUrl();
  new contentUri(super.contentUri) : super.contentUri();
  new file(super.file) : super.file();

  Future<void>? lastPause;
  int _positionGeneration = 0;
  bool _disposed = false;

  @override
  Future<Duration?> get position async {
    if (_disposed) return null;
    final generation = _positionGeneration;
    final sampledPosition = await super.position;
    // A poll already in flight can overwrite completion or a newer seek.
    if (generation != _positionGeneration || sampledPosition == null) {
      return null;
    }
    // Let the native completion event stop playback before exposing Replay.
    // A position poll can reach the end before Android delivers that event.
    if (!value.isCompleted &&
        value.duration > Duration.zero &&
        sampledPosition >= value.duration) {
      return value.duration - const Duration(microseconds: 1);
    }
    return sampledPosition;
  }

  @override
  Future<void> pause() {
    if (_disposed) return Future<void>.value();
    _positionGeneration++;
    return lastPause = super.pause();
  }

  Future<void> seekFromControls(Duration position) async {
    if (_disposed) return;
    _positionGeneration++;
    await super.seekTo(position);
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (_disposed) return;
    // video_player pauses and asynchronously seeks to the end on completion.
    // The native player is already there. A second native seek can interfere
    // with replay, so update the displayed time without moving playback.
    if (position == value.duration && position > Duration.zero) {
      if (value.isCompleted) {
        value = value.copyWith(position: position);
        // Recompute the cue at the final position using the current offset.
        setCaptionOffset(value.captionOffset);
      }
      return;
    }
    await seekFromControls(position);
  }

  @override
  Future<void> dispose() {
    _disposed = true;
    _positionGeneration++;
    return super.dispose();
  }
}
