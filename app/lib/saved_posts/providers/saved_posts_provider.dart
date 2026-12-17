import 'dart:async';

import 'package:craftsky_app/feed/providers/post_record_overlay.dart';
import 'package:craftsky_app/saved_posts/data/saved_post_repository.dart';
import 'package:craftsky_app/saved_posts/models/saved_post.dart';
import 'package:craftsky_app/saved_posts/models/saved_post_keys.dart';
import 'package:craftsky_app/saved_posts/providers/account_saved_post_state_provider.dart';
import 'package:craftsky_app/saved_posts/providers/saved_post_repository_provider.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/observability/consumed_failure.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:craftsky_app/shared/widgets/retained_page.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'saved_posts_provider.g.dart';
part 'saved_posts_provider.mapper.dart';

@immutable
@MappableClass(generateMethods: GenerateMethods.copy | GenerateMethods.equals)
final class SavedPostListState with SavedPostListStateMappable {
  new({
    required List<SavedPostItem> items,
    this.cursor,
    this.isLoadingMore = false,
    this.incrementalError,
  }) : items = List.unmodifiable(items);

  factory fromPage(SavedPostPage page) =>
      SavedPostListState(items: page.items, cursor: page.cursor);

  final List<SavedPostItem> items;
  final String? cursor;
  final bool isLoadingMore;
  final Object? incrementalError;

  SavedPostListState appendPage(SavedPostPage page) {
    final knownUris = items.map((item) => item.post.uri).toSet();
    return SavedPostListState(
      items: [
        ...items,
        ...page.items.where((item) => knownUris.add(item.post.uri)),
      ],
      cursor: page.cursor,
    );
  }

  SavedPostListState withIncrementalError(Object error) =>
      copyWith(isLoadingMore: false, incrementalError: error);

  @override
  String toString() => 'SavedPostListState(<redacted>)';
}

bool isInvalidSavedPostCursorError(Object error) =>
    error is ApiBadRequest && error.code == 'invalid_cursor';

@riverpod
class SavedPosts extends _$SavedPosts {
  @override
  Future<SavedPostListState> build(SavedPostListKey key) async {
    listenForPostEdits(ref, () {
      final current = state.value;
      if (current == null) return;
      state = AsyncData(
        current.copyWith(
          items: [
            for (final item in current.items)
              if (applyPostRecordOverlay(ref, item.post, reconcile: false)
                  case final post?)
                item.copyWith(post: post),
          ],
        ),
      );
    });
    final generation = captureSavedPostAccountBoundary(ref);
    ref.watch(savedPostAccountBoundaryProvider);
    final repository = await ref.watch(
      accountSavedPostRepositoryProvider(key.account).future,
    );
    final page = await _reload(repository, state.value?.items.length ?? 0);
    if (isSavedPostAccountBoundaryCurrent(ref, generation)) {
      _reconcilePage(page);
    }
    return SavedPostListState.fromPage(_withPostEdits(page));
  }

  Future<void> loadMore() async {
    final reporter = ref.read(errorReporterProvider);
    final generation = captureSavedPostAccountBoundary(ref);
    final current = state.value;
    if (current == null || current.cursor == null || current.isLoadingMore) {
      return;
    }
    state = AsyncData(
      current.copyWith(isLoadingMore: true, incrementalError: null),
    );
    var dispatched = false;
    try {
      final repository = await ref.read(
        accountSavedPostRepositoryProvider(key.account).future,
      );
      dispatched = true;
      final page = await repository.list(
        scope: key.scope,
        sort: key.sort,
        cursor: current.cursor,
      );
      if (!isSavedPostAccountBoundaryCurrent(ref, generation)) return;
      _reconcilePage(page);
      final appended = current.appendPage(_withPostEdits(page));
      state = AsyncData(
        appended.copyWith(
          items: [
            for (final item in appended.items)
              if (applyPostRecordOverlay(ref, item.post, reconcile: false)
                  case final post?)
                item.copyWith(post: post),
          ],
        ),
      );
    } on Object catch (error, stackTrace) {
      if (!isSavedPostAccountBoundaryCurrent(ref, generation)) return;
      if (isInvalidSavedPostCursorError(error)) {
        await _restart(current, generation);
      } else {
        if (dispatched) {
          reportConsumedFailure(
            error,
            stackTrace,
            reporter: reporter,
            feature: 'SavedPosts',
            operation: 'savedPosts.loadMore',
            accountDid: key.account.did.value,
          );
        }
        state = AsyncData(current.withIncrementalError(error));
      }
    }
  }

  Future<void> refresh() => _restart(
    state.value,
    captureSavedPostAccountBoundary(ref),
  );

  Future<void> _restart(
    SavedPostListState? previous,
    int generation,
  ) async {
    final reporter = ref.read(errorReporterProvider);
    var dispatched = false;
    try {
      final repository = await ref.read(
        accountSavedPostRepositoryProvider(key.account).future,
      );
      dispatched = true;
      final page = await _reload(repository, previous?.items.length ?? 0);
      if (!isSavedPostAccountBoundaryCurrent(ref, generation)) return;
      _reconcilePage(page);
      state = AsyncData(SavedPostListState.fromPage(_withPostEdits(page)));
    } on Object catch (error, stackTrace) {
      if (!isSavedPostAccountBoundaryCurrent(ref, generation)) return;
      if (previous != null && dispatched) {
        reportConsumedFailure(
          error,
          stackTrace,
          reporter: reporter,
          feature: 'SavedPosts',
          operation: 'savedPosts.refresh',
          accountDid: key.account.did.value,
        );
      }
      state = previous == null
          ? AsyncError(error, stackTrace)
          : AsyncData(previous.withIncrementalError(error));
    }
  }

  Future<SavedPostPage> _reload(
    SavedPostRepository repository,
    int count,
  ) async {
    final generation = captureSavedPostAccountBoundary(ref);
    final page = await reloadLoadedRange<SavedPostItem, String>(
      minimumItems: count,
      key: (item) => item.post.uri,
      fetch: (cursor) async {
        final page = await repository.list(
          scope: key.scope,
          sort: key.sort,
          cursor: cursor,
        );
        if (!isSavedPostAccountBoundaryCurrent(ref, generation)) {
          throw const ApiCanceled();
        }
        return (items: page.items, cursor: page.cursor);
      },
    );
    return SavedPostPage(items: page.items, cursor: page.cursor);
  }

  void removeConfirmed(AtUri uri) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        items: current.items.where((item) => item.post.uri != uri).toList(),
      ),
    );
  }

  void upsertConfirmed(SavedPostItem item) {
    final current = state.value;
    if (current == null) return;
    final remaining = current.items
        .where((existing) => existing.post.uri != item.post.uri)
        .toList();
    final items = [...remaining, item]
      ..sort(
        (a, b) => key.sort == SavedPostSort.newest
            ? b.savedAt.compareTo(a.savedAt)
            : a.savedAt.compareTo(b.savedAt),
      );
    state = AsyncData(current.copyWith(items: items));
  }

  void _reconcilePage(SavedPostPage page) {
    final notifier = ref.read(
      accountSavedPostStateProvider(key.account).notifier,
    );
    page.items.forEach(notifier.reconcileSavedItem);
  }

  SavedPostPage _withPostEdits(SavedPostPage page) => page.copyWith(
    items: [
      for (final item in page.items)
        if (applyPostRecordOverlay(ref, item.post) case final post?)
          item.copyWith(post: post),
    ],
  );
}

void refreshLiveSavedPostListsAfterFolderDeletion(
  Ref ref, {
  required SavedPostListKey folderKey,
  required bool deleteSaves,
}) {
  final folderId = folderKey.scope.folderId;
  if (folderId == null) return;

  for (final sort in SavedPostSort.values) {
    final sourceKey = SavedPostListKey(
      account: folderKey.account,
      scope: SavedPostScope.folder(folderId),
      sort: sort,
    );
    if (ref.read(savedPostsProvider(sourceKey).exists)) {
      ref.invalidate(savedPostsProvider(sourceKey));
    }

    if (!deleteSaves) {
      final destinationKey = SavedPostListKey(
        account: folderKey.account,
        scope: const SavedPostScope.unfiled(),
        sort: sort,
      );
      if (ref.read(savedPostsProvider(destinationKey).exists)) {
        ref.invalidate(savedPostsProvider(destinationKey));
      }
    }
  }
}
