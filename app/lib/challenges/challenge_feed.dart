import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/challenges/challenge_info.dart';
import 'package:craftsky_app/challenges/challenges.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/search/providers/search_repository_provider.dart';
import 'package:craftsky_app/search/widgets/search_result_post_card.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/observability/consumed_failure.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:craftsky_app/shared/widgets/craftsky_empty_state.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ChallengeFeed extends ConsumerWidget {
  const new({required this.slug, super.key});
  final String slug;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = challengeDetailProvider(slug);
    return ref
        .watch(provider)
        .when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(child: StitchProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(provider),
              child: Text(l10n.challengeRetryFeed),
            ),
          ),
          data: (event) => event == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l10n.challengeUnavailable),
                      TextButton(
                        onPressed: () => const FeedRoute().go(context),
                        child: Text(l10n.challengeHome),
                      ),
                    ],
                  ),
                )
              : _Results(
                  key: ValueKey((
                    ref.watch(browsingContextProvider),
                    slug,
                    event['hashtag'],
                  )),
                  event: event,
                ),
        );
  }
}

class _Results extends ConsumerStatefulWidget {
  const new({required this.event, super.key});
  final ChallengeData event;
  @override
  ConsumerState<_Results> createState() => _ResultsState();
}

class _ResultsState extends ConsumerState<_Results> {
  final posts = <Post>[];
  String? cursor;
  bool busy = false;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    final reporter = ref.read(errorReporterProvider);
    try {
      final criteria = challengeCriteria(
        (widget.event['hashtag'] as String).toLowerCase(),
      );
      final page = await ref.read(searchRepositoryProvider).searchAdvanced({
        'criteria': base64Url
            .encode(utf8.encode(jsonEncode(criteria)))
            .replaceAll('=', ''),
        'limit': '20',
        'cursor': ?cursor,
      });
      if (!mounted) return;
      final seen = posts.map((p) => p.uri).toSet();
      posts.addAll(page.items.where((p) => seen.add(p.uri)));
      cursor = page.cursor;
    } on Object catch (e, stack) {
      if (!mounted) return;
      reportConsumedFailure(
        e,
        stack,
        reporter: reporter,
        feature: 'challenges',
        operation: 'load',
      );
      failed = true;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () async {
      ref
        ..invalidate(activeChallengesProvider)
        ..invalidate(challengeDetailProvider(widget.event['slug'] as String));
    },
    child: posts.isEmpty && !busy && !failed && cursor == null
        ? CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Builder(
                  builder: (context) {
                    final l10n = AppLocalizations.of(context);
                    final tag = widget.event['hashtag'] as String;
                    return CraftskyEmptyState(
                      icon: CraftskyIcons.trophy,
                      title: l10n.challengeEmpty,
                      subtitle: widget.event['status'] == 'active'
                          ? l10n.challengeInvitation(tag)
                          : l10n.challengeClosedEmpty(tag),
                      actionLabel: l10n.challengeView,
                      onAction: () => showChallengeInfo(
                        context,
                        ref,
                        widget.event['slug'] as String,
                      ),
                    );
                  },
                ),
              ),
            ],
          )
        : ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: posts.length + 1,
            itemBuilder: (context, i) {
              final l10n = AppLocalizations.of(context);
              if (i < posts.length) {
                return SearchResultPostCard(
                  key: ValueKey(posts[i].uri),
                  post: posts[i],
                );
              }
              if (busy) return const Center(child: StitchProgressIndicator());
              if (failed || cursor != null) {
                return TextButton(
                  onPressed: load,
                  child: Text(
                    failed ? l10n.challengeRetry : l10n.challengeMore,
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
  );
}
