import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/providers/composer_video_controller.dart';
import 'package:craftsky_app/feed/widgets/android_video_adapter.dart';
import 'package:craftsky_app/feed/widgets/caption_uri_resource.dart';
import 'package:craftsky_app/feed/widgets/native_video_controller.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/errors/app_error_mapper.dart';
import 'package:craftsky_app/shared/image/image_cache_providers.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

const _playbackStartupGracePeriod = Duration(seconds: 1);

double nativeVideoAspectRatio({required int? width, required int? height}) {
  if (width == null || height == null || width <= 0 || height <= 0) {
    return 16 / 9;
  }
  return (width / height).clamp(0.5, 2.4);
}

final class NativeVideoPlayer extends StatefulWidget {
  const new({
    required this.video,
    super.key,
    this.loadCaption,
    this.reporter = const NoopErrorReporter(),
    this.createCaptionResource = createCaptionUriResource,
    this.createAdapter,
    this.playbackCoordinator,
  }) : localSelection = null,
       localSource = null;

  const new local({
    required this.localSelection,
    required this.localSource,
    super.key,
    this.reporter = const NoopErrorReporter(),
    this.createAdapter,
    this.playbackCoordinator,
  }) : video = null,
       loadCaption = null,
       createCaptionResource = createCaptionUriResource;

  final PostVideo? video;
  final LocalVideoSelection? localSelection;
  final Uri? localSource;
  final ErrorReporter reporter;
  final Future<String> Function(String route)? loadCaption;
  final Future<CaptionUriResource> Function(String data) createCaptionResource;
  final NativeVideoViewAdapter Function()? createAdapter;
  final NativeVideoPlaybackCoordinator? playbackCoordinator;

  @override
  State<NativeVideoPlayer> createState() => _NativeVideoPlayerState();
}

final class _NativeVideoPlayerState extends State<NativeVideoPlayer>
    with WidgetsBindingObserver {
  NativeVideoController? _lifecycle;
  NativeVideoViewAdapter? _adapter;
  StreamSubscription<Object>? _errorSubscription;
  StreamSubscription<bool>? _readySubscription;
  StreamSubscription<bool>? _playingSubscription;
  Timer? _failureTimer;
  Uri? _playlist;
  bool _ready = false;
  bool _failed = false;
  bool _disposed = false;
  final List<CaptionUriResource> _captionResources = [];
  List<NativeVideoCaptionTrack> _captions = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final playlist =
        widget.localSource ?? Uri.tryParse(widget.video?.playlist ?? '');
    final allowed = widget.localSelection != null
        ? const {'file', 'content', 'blob'}.contains(playlist?.scheme)
        : playlist?.scheme == 'https';
    if (playlist == null || !allowed) {
      _failed = true;
      return;
    }
    _playlist = playlist;
  }

  NativeVideoViewAdapter _createAdapter(Uri playlist) {
    if (defaultTargetPlatform == TargetPlatform.android &&
        const {'https', 'file', 'content'}.contains(playlist.scheme)) {
      return AndroidVideoAdapter(reporter: widget.reporter);
    }
    return MediaKitNativeVideoAdapter(reporter: widget.reporter);
  }

  void _startPlayback() {
    final playlist = _playlist;
    if (playlist == null || _adapter != null || _failed) return;
    final adapter = widget.createAdapter?.call() ?? _createAdapter(playlist);
    _adapter = adapter;
    _lifecycle = NativeVideoController(
      adapter,
      playbackCoordinator: widget.playbackCoordinator,
    );
    _errorSubscription = adapter.playbackErrors.listen((error) {
      final context = _playbackContext(
        adapter,
        stage: 'playback_stream',
        outcome: _ready ? DiagnosticOutcome.terminal : DiagnosticOutcome.retry,
      );
      final message = DiagnosticMessage(
        'video playback failed',
        context: context,
      );
      if (_ready) {
        Logger('NativeVideoPlayer').severe(message, error);
        unawaited(
          GuardedErrorReporter(
            widget.reporter,
          ).captureException(error, context: context),
        );
      } else {
        Logger('NativeVideoPlayer').warning(message, error);
      }

      if (_ready) {
        _fail();
        return;
      }
      _failureTimer ??= Timer(_playbackStartupGracePeriod, () {
        _failureTimer = null;
        if (!_ready) _fail();
      });
    });
    _readySubscription = adapter.playbackReadyChanges.listen((ready) {
      if (!ready) return;
      _ready = true;
      _failureTimer?.cancel();
      _failureTimer = null;
      if (mounted) setState(() {});
    });
    _playingSubscription = adapter.playingChanges.listen((playing) {
      if (playing) unawaited(_lifecycle?.didStartPlayback());
    });
    setState(() {});
    unawaited(_loadCaptions());
    if (widget.localSelection != null) {
      // Attach the texture before opening a local file that can decode
      // immediately.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) unawaited(_open(playlist));
      });
    } else {
      unawaited(_open(playlist));
    }
  }

  void _fail() {
    if (mounted) setState(() => _failed = true);
  }

  Future<void> _open(Uri playlist) async {
    try {
      await _lifecycle!.open(playlist, play: true);
    } on Object catch (error, stack) {
      final context = _playbackContext(
        _adapter,
        stage: 'playback_open',
        outcome: DiagnosticOutcome.terminal,
      );
      Logger('NativeVideoPlayer').severe(
        DiagnosticMessage('video playback failed', context: context),
        error,
        stack,
      );
      unawaited(
        GuardedErrorReporter(widget.reporter).captureException(
          error,
          stackTrace: stack,
          context: context,
        ),
      );
      _fail();
    }
  }

  ReportContext _playbackContext(
    NativeVideoViewAdapter? adapter, {
    required String stage,
    required DiagnosticOutcome outcome,
  }) => ReportContext(
    feature: 'Video',
    operation: 'playback',
    classification: 'video.playback.failed',
    outcome: outcome,
    safeDiagnostics: {
      'failureStage': stage,
      'playbackSource': widget.localSelection == null ? 'published' : 'local',
      if (adapter is MediaKitNativeVideoAdapter) 'playbackBackend': 'media_kit',
      if (adapter is AndroidVideoAdapter)
        'playbackBackend': 'android_video_player',
      if (adapter case NativeVideoFullscreenAdapter(:final isFullscreen))
        'playbackFullscreen': isFullscreen,
    },
  );

  Future<void> _loadCaptions() async {
    final load = widget.loadCaption;
    if (load == null) return;
    final captions = <NativeVideoCaptionTrack>[];
    final resources = <CaptionUriResource>[];
    for (final caption
        in (widget.video?.captions ?? const <PostVideoCaption>[])) {
      var stage = 'caption_fetch';
      try {
        final data = await load(caption.uri);
        stage = 'caption_resource';
        final resource = await widget.createCaptionResource(data);
        resources.add(resource);
        captions.add(
          NativeVideoCaptionTrack(
            language: caption.lang,
            label: caption.name,
            uri: resource.uri,
          ),
        );
      } on Object catch (error, stackTrace) {
        // A bad optional caption must not make the video unavailable.
        _reportCaptionFailure(error, stackTrace, stage: stage);
      }
    }
    if (_disposed) {
      await Future.wait(resources.map((resource) => resource.dispose()));
      return;
    }
    _captionResources.addAll(resources);
    if (mounted) setState(() => _captions = captions);
  }

  Future<void> _selectCaption(NativeVideoCaptionTrack? track) async {
    try {
      await _lifecycle?.selectCaption(track);
    } on Object catch (error, stackTrace) {
      if (_disposed) return;
      _reportCaptionFailure(error, stackTrace, stage: 'caption_select');
    }
  }

  void _reportCaptionFailure(
    Object error,
    StackTrace stackTrace, {
    required String stage,
  }) {
    final mapped = AppErrorMapper.map(
      error,
      source: 'video',
      fallbackClassification: 'video.caption.failed',
    );
    final message = DiagnosticMessage(
      'video caption unavailable',
      context: ReportContext(
        feature: 'NativeVideoPlayer',
        operation: 'video.caption',
        classification: mapped.sentryClassification,
        safeDiagnostics: {...mapped.safeDiagnostics, 'failureStage': stage},
      ),
    );
    if (mapped.reportable) {
      Logger('NativeVideoPlayer').severe(message, error, stackTrace);
      unawaited(
        GuardedErrorReporter(widget.reporter).captureException(
          error,
          stackTrace: stackTrace,
          context: message.context,
        ),
      );
    } else {
      Logger('NativeVideoPlayer').warning(message, error, stackTrace);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_lifecycle?.didEnterBackground());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _failureTimer?.cancel();
    unawaited(_errorSubscription?.cancel());
    unawaited(_readySubscription?.cancel());
    unawaited(_playingSubscription?.cancel());
    unawaited(_lifecycle?.dispose());
    for (final resource in _captionResources) {
      unawaited(resource.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = theme.extension<RadiusTheme>()?.r2 ?? const RadiusTheme().r2;
    final ratio = nativeVideoAspectRatio(
      width: widget.localSelection?.width ?? widget.video?.aspectRatio?.width,
      height:
          widget.localSelection?.height ?? widget.video?.aspectRatio?.height,
    );
    return Semantics(
      label: widget.localSelection?.altText ?? widget.video?.alt ?? 'Video',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: DecoratedBox(
                key: const Key('native-video-outline'),
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(radius),
                ),
                child: ClipRRect(
                  key: const Key('native-video-clip'),
                  borderRadius: BorderRadius.circular(radius),
                  child: AspectRatio(
                    aspectRatio: ratio,
                    child: _failed
                        ? ColoredBox(
                            color: Colors.black12,
                            child: Center(
                              child: Text(
                                AppLocalizations.of(
                                  context,
                                ).postVideoUnavailable,
                              ),
                            ),
                          )
                        : Stack(
                            fit: StackFit.expand,
                            children: [
                              if (_adapter case final adapter?)
                                VisibilityDetector(
                                  key: widget.localSelection == null
                                      ? ValueKey(
                                          'native-video-${widget.video!.cid}',
                                        )
                                      : ObjectKey(this),
                                  onVisibilityChanged: (info) => unawaited(
                                    _lifecycle?.setVisible(
                                      visible: info.visibleFraction > 0.5,
                                    ),
                                  ),
                                  child: adapter.buildView(aspectRatio: ratio),
                                ),
                              if (!_ready)
                                _NativeVideoThumbnail(
                                  thumbnail: widget.video?.thumbnail,
                                  posterBytes:
                                      widget.localSelection?.posterBytes,
                                  loading: _adapter != null,
                                  onPlay: _startPlayback,
                                ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
          if (_captions.isNotEmpty)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: PopupMenuButton<int>(
                key: const Key('native-video-caption-menu'),
                tooltip: AppLocalizations.of(context).postVideoCaptions,
                icon: const Icon(Icons.closed_caption_outlined),
                onSelected: (index) => unawaited(
                  _selectCaption(index < 0 ? null : _captions[index]),
                ),
                itemBuilder: (context) => [
                  PopupMenuItem<int>(
                    value: -1,
                    child: Text(
                      AppLocalizations.of(context).postVideoCaptionsOff,
                    ),
                  ),
                  for (var i = 0; i < _captions.length; i++)
                    PopupMenuItem<int>(
                      value: i,
                      child: Text(_captions[i].label),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _NativeVideoThumbnail extends ConsumerWidget {
  const new({
    required this.thumbnail,
    required this.loading,
    required this.onPlay,
    this.posterBytes,
  });

  final Uint8List? posterBytes;
  final String? thumbnail;
  final bool loading;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uri = Uri.tryParse(thumbnail ?? '');
    return ColoredBox(
      key: const Key('native-video-thumbnail'),
      color: Colors.black12,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (posterBytes != null && posterBytes!.isNotEmpty)
            Image.memory(posterBytes!, fit: BoxFit.contain)
          else if (uri != null && uri.scheme == 'https')
            CachedNetworkImage(
              imageUrl: uri.toString(),
              cacheManager: ref.watch(feedImageCacheManagerProvider),
              fit: BoxFit.cover,
              errorWidget: (_, _, _) => const SizedBox(
                key: Key('native-video-thumbnail-fallback'),
              ),
            ),
          Center(
            child: loading
                ? const CircularProgressIndicator()
                : IconButton.filledTonal(
                    key: const Key('native-video-thumbnail-play'),
                    tooltip: AppLocalizations.of(context).nativeVideoPlay,
                    onPressed: onPlay,
                    icon: const Icon(Icons.play_arrow),
                  ),
          ),
        ],
      ),
    );
  }
}
