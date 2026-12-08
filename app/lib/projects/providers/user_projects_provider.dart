import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/providers/like_post_overlay.dart';
import 'package:craftsky_app/feed/providers/post_record_overlay.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/projects/models/user_projects_state.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/browsing/content_read_guard.dart';
import 'package:craftsky_app/shared/widgets/retained_page.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'user_projects_provider.g.dart';

const userProjectsPageLimit = 10;

@riverpod
class UserProjects extends _$UserProjects {
  static String formatLogValue(Object? value) => value.toString();

  @override
  Future<UserProjectsState> build(Did did, {BrowsingContext? audience}) async {
    final read = await ContentReadGuard.captureWhenReady(ref);
    read.requireCurrent(discarded: const ApiCanceled());
    if (audience != null && read.context != audience) {
      throw const ContentReadDiscarded();
    }

    listenForPostEdits(ref, () {
      final current = state.value;
      if (current == null) return;
      state = AsyncData(
        current.copyWith(items: applyLoadedPostEdits(ref, current.items)),
      );
    });
    if (!ref.watch(isGuestBrowsingProvider)) {
      ref.watch(activeContentLanguagePolicyProvider);
    }
    ref.watch(postRepositoryProvider);
    final page = await _reload(state.value?.items.length ?? 0);
    return UserProjectsState(
      items: applyPostRecordListOverlays(
        ref,
        page.items,
        listKey: ('author-projects', did),
        includeProjectUpdates: false,
        includes: (post) =>
            post.author.did == did &&
            post.reply == null &&
            post.project != null,
      ).map((post) => applyPostInteractionOverlays(ref, post)).toList(),
      cursor: page.cursor,
      pinnedPostUri: page.pinnedPostUri,
    );
  }

  Future<PostPage> _reload(int count) async {
    final operation = ContentReadGuard.capture(ref);
    final repo = ref.read(postRepositoryProvider);
    String? pinned;
    final page = await reloadLoadedRange<Post, String>(
      minimumItems: count,
      key: (post) => post.uri,
      fetch: (cursor) async {
        final page = await repo.listProjectsByAuthor(
          did,
          cursor: cursor,
          limit: userProjectsPageLimit,
        );
        operation.requireCurrent(discarded: const ApiCanceled());
        if (cursor == null) pinned = page.pinnedPostUri;
        return (items: page.items, cursor: page.cursor);
      },
    );
    return PostPage(
      items: page.items,
      cursor: page.cursor,
      pinnedPostUri: pinned,
    );
  }

  Future<void> loadMore() async {
    if (!state.hasValue || state.isLoading) return;
    final current = state.requireValue;
    if (!current.hasMore) return;
    final accountOperation = ContentReadGuard.capture(ref);

    state = const AsyncLoading<UserProjectsState>();

    final next = await AsyncValue.guard(() async {
      final repo = ref.read(postRepositoryProvider);
      late final PostPage page;
      try {
        page = await repo.listProjectsByAuthor(
          did,
          cursor: current.cursor,
          limit: userProjectsPageLimit,
        );
      } on ApiBadRequest catch (error) {
        if (error.code != 'invalid_cursor') rethrow;
        accountOperation.requireCurrent(discarded: const ApiCanceled());
        final restarted = await _reload(current.items.length);
        accountOperation.requireCurrent(discarded: const ApiCanceled());
        return UserProjectsState(
          items: applyPostRecordListOverlays(
            ref,
            restarted.items,
            listKey: ('author-projects', did),
            includeProjectUpdates: false,
            includes: (post) =>
                post.author.did == did &&
                post.reply == null &&
                post.project != null,
          ).map((post) => applyPostInteractionOverlays(ref, post)).toList(),
          cursor: restarted.cursor,
          pinnedPostUri: restarted.pinnedPostUri,
        );
      }
      accountOperation.requireCurrent(discarded: const ApiCanceled());
      observePostListMembership(ref, page.items, ('author-projects', did));
      for (final post in page.items) {
        applyPostRecordOverlay(ref, post);
      }
      return UserProjectsState(
        items: applyPostRecordListOverlays(
          ref,
          [...current.items, ...page.items],
          listKey: ('author-projects', did),
          includeProjectUpdates: false,
          reconcile: false,
          includes: (post) =>
              post.author.did == did &&
              post.reply == null &&
              post.project != null,
        ).map((post) => applyPostInteractionOverlays(ref, post)).toList(),
        cursor: page.cursor,
        pinnedPostUri: current.pinnedPostUri,
      );
    });

    accountOperation.publish(
      () => state = next.whenData(
        (value) =>
            value.copyWith(items: applyLoadedPostEdits(ref, value.items)),
      ),
    );
  }
}
