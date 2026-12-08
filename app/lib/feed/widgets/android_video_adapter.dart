import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:craftsky_app/feed/widgets/native_video_controller.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// Uses Android's native player for published videos and composer previews.
final class AndroidVideoAdapter
    implements NativeVideoViewAdapter, NativeVideoFullscreenAdapter {
  new({required this._reporter});

  final ErrorReporter _reporter;
  final _errors = StreamController<Object>.broadcast();
  final _ready = StreamController<bool>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  VideoPlayerController? _player;
  Future<void>? _initialization;
  int _captionSelection = 0;
  bool _initialized = false;
  bool _disposed = false;
  bool _muted = false;
  bool _paused = false;
  bool _isFullscreen = false;
  bool _wasPlaying = false;
  bool _reportedError = false;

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
      'https' => VideoPlayerController.networkUrl(playlist),
      'content' => VideoPlayerController.contentUri(playlist),
      'file' => VideoPlayerController.file(File.fromUri(playlist)),
      _ => throw DiagnosticStateError('Unsupported Android video source'),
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
      _errors.add(DiagnosticStateError('Android video playback failed'));
    }
  }

  @override
  Future<void> pause() async {
    _paused = true;
    if (_initialized) await _player?.pause();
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
      final captions = track == null
          ? null
          : WebVTTCaptionFile(await File.fromUri(track.uri).readAsString());
      if (_disposed || selection != _captionSelection) return;
      await player.setClosedCaptionFile(
        captions == null ? null : Future.value(captions),
      );
    } on Object {
      if (!_disposed && selection == _captionSelection) rethrow;
    }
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
    VideoPlayerController player, {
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
            onPlayPause: () =>
                unawaited(value.isPlaying ? player.pause() : player.play()),
            onSeek: (position) => unawaited(
              player.seekTo(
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
    VideoPlayerController player,
    double aspectRatio,
  ) async {
    if (_isFullscreen) return;
    _isFullscreen = true;
    final navigator = Navigator.of(context, rootNavigator: true);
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
          SystemChrome.setPreferredOrientations(const []),
        ]);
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
