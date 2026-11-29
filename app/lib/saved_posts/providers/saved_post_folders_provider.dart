import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/saved_posts/models/saved_post.dart';
import 'package:craftsky_app/saved_posts/models/saved_post_error.dart';
import 'package:craftsky_app/saved_posts/models/saved_post_folder.dart';
import 'package:craftsky_app/saved_posts/models/saved_post_keys.dart';
import 'package:craftsky_app/saved_posts/providers/account_saved_post_state_provider.dart';
import 'package:craftsky_app/saved_posts/providers/saved_post_repository_provider.dart';
import 'package:craftsky_app/saved_posts/providers/saved_posts_provider.dart';
import 'package:craftsky_app/shared/observability/consumed_failure.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'saved_post_folders_provider.g.dart';
part 'saved_post_folders_provider.mapper.dart';

@immutable
@MappableClass(generateMethods: GenerateMethods.copy | GenerateMethods.equals)
final class SavedPostFolderListState with SavedPostFolderListStateMappable {
  new({
    required List<SavedPostFolder> items,
    this.cursor,
    this.isLoadingMore = false,
    this.incrementalError,
    this.mutationFailure,
    this.deletedFolderId,
    Map<String, SavedPostFolder> retainedFolders = const {},
  }) : items = List.unmodifiable(items),
       retainedFolders = Map.unmodifiable(retainedFolders);

  factory fromPage(SavedPostFolderPage page) =>
      SavedPostFolderListState(items: page.items, cursor: page.cursor);

  final List<SavedPostFolder> items;
  final String? cursor;
  final bool isLoadingMore;
  final Object? incrementalError;
  final SavedPostFailure? mutationFailure;
  final String? deletedFolderId;
  final Map<String, SavedPostFolder> retainedFolders;

  List<SavedPostFolder> get displayItems {
    if (retainedFolders.isEmpty) return items;
    final ids = items.map((item) => item.id).toSet();
    return [
      ...items,
      ...retainedFolders.values.where((retained) => !ids.contains(retained.id)),
    ];
  }

  SavedPostFolder? folderById(String id) {
    for (final folder in items) {
      if (folder.id == id) return folder;
    }
    return retainedFolders[id];
  }

  SavedPostFolderListState appendPage(SavedPostFolderPage page) {
    final knownIds = items.map((folder) => folder.id).toSet();
    final nextItems = [
      ...items,
      ...page.items.where((folder) => knownIds.add(folder.id)),
    ];
    final nextRetained = {...retainedFolders}
      ..removeWhere((id, _) => knownIds.contains(id));
    return SavedPostFolderListState(
      items: nextItems,
      cursor: page.cursor,
      mutationFailure: mutationFailure,
      deletedFolderId: deletedFolderId,
      retainedFolders: nextRetained,
    );
  }

  SavedPostFolderListState afterConfirmedMutation({
    SavedPostFolder? retain,
    String? deletedFolderId,
  }) {
    final nextRetained = {...retainedFolders};
    if (retain != null) nextRetained[retain.id] = retain;
    return SavedPostFolderListState(
      items: items,
      deletedFolderId: deletedFolderId,
      retainedFolders: nextRetained,
    );
  }

  SavedPostFolderListState restartPage(SavedPostFolderPage page) {
    final pageIds = page.items.map((folder) => folder.id).toSet();
    return SavedPostFolderListState(
      items: page.items,
      cursor: page.cursor,
      deletedFolderId: deletedFolderId,
      retainedFolders: {...retainedFolders}
        ..removeWhere((id, _) => pageIds.contains(id)),
    );
  }

  SavedPostFolderListState removeFolder(String id) => SavedPostFolderListState(
    items: items.where((folder) => folder.id != id).toList(),
    cursor: cursor,
    retainedFolders: {...retainedFolders}..remove(id),
  );

  SavedPostFolderListState replaceFolder(SavedPostFolder folder) {
    final existsInItems = items.any((item) => item.id == folder.id);
    return SavedPostFolderListState(
      items: [
        for (final item in items)
          if (item.id == folder.id) folder else item,
      ],
      retainedFolders: {
        ...retainedFolders,
        if (!existsInItems) folder.id: folder,
      },
    );
  }

  @override
  String toString() => 'SavedPostFolderListState(<redacted>)';
}

@riverpod
class SavedPostFolders extends _$SavedPostFolders {
  int _readRevision = 0;
  bool _restarting = false;

  @override
  Future<SavedPostFolderListState> build(AccountKey account) async {
    _readRevision++;
    _restarting = false;
    ref.watch(savedPostAccountBoundaryProvider);
    final repository = await ref.watch(
      accountSavedPostRepositoryProvider(account).future,
    );
    final page = await repository.listFolders();
    return SavedPostFolderListState.fromPage(page);
  }

  Future<void> loadMore() async {
    final reporter = ref.read(errorReporterProvider);
    final generation = captureSavedPostAccountBoundary(ref);
    final current = state.value;
    if (current == null ||
        current.cursor == null ||
        current.isLoadingMore ||
        _restarting) {
      return;
    }
    final revision = ++_readRevision;
    state = AsyncData(
      current.copyWith(isLoadingMore: true, incrementalError: null),
    );
    var dispatched = false;
    try {
      final repository = await ref.read(
        accountSavedPostRepositoryProvider(account).future,
      );
      dispatched = true;
      final page = await repository.listFolders(cursor: current.cursor);
      if (!_isCurrentRead(generation, revision)) return;
      state = AsyncData(state.requireValue.appendPage(page));
    } on Object catch (error, stackTrace) {
      if (!_isCurrentRead(generation, revision)) return;
      final latest = state.requireValue;
      if (isInvalidSavedPostCursorError(error)) {
        await _restart(latest, generation);
      } else {
        if (dispatched) {
          reportConsumedFailure(
            error,
            stackTrace,
            reporter: reporter,
            feature: 'SavedPosts',
            operation: 'savedPosts.folders.loadMore',
            accountDid: account.did.value,
          );
        }
        state = AsyncData(
          latest.copyWith(isLoadingMore: false, incrementalError: error),
        );
      }
    }
  }

  Future<void> retry() {
    final current = state.value;
    if (current == null || current.incrementalError == null) {
      return Future.value();
    }
    if (current.cursor != null) return loadMore();
    return _restart(current, captureSavedPostAccountBoundary(ref));
  }

  Future<SavedPostFolder?> create(String name) async {
    final reporter = ref.read(errorReporterProvider);
    var dispatched = false;
    final generation = captureSavedPostAccountBoundary(ref);
    _clearMutationFailure();
    try {
      final repository = await ref.read(
        accountSavedPostRepositoryProvider(account).future,
      );
      dispatched = true;
      final folder = await repository.createFolder(name);
      if (!isSavedPostAccountBoundaryCurrent(ref, generation)) return null;
      final current = state.value;
      if (current != null) {
        final awaitingRestart = current.afterConfirmedMutation(retain: folder);
        state = AsyncData(awaitingRestart);
        await _restart(awaitingRestart, generation);
      }
      return folder;
    } on Object catch (error, stackTrace) {
      _recordMutationFailure(
        error,
        stackTrace,
        operation: SavedPostOperation.createFolder,
        diagnosticOperation: 'savedPosts.folders.createFolder',
        reporter: reporter,
        dispatched: dispatched,
        generation: generation,
      );
      return null;
    }
  }

  Future<SavedPostFolder?> rename(String id, String name) async {
    final reporter = ref.read(errorReporterProvider);
    var dispatched = false;
    final generation = captureSavedPostAccountBoundary(ref);
    _clearMutationFailure();
    String normalized;
    try {
      normalized = normalizeSavedPostFolderName(name);
    } on SavedPostFolderNameException {
      return null;
    }
    try {
      final repository = await ref.read(
        accountSavedPostRepositoryProvider(account).future,
      );
      dispatched = true;
      final folder = await repository.renameFolder(id, normalized);
      if (!isSavedPostAccountBoundaryCurrent(ref, generation)) return null;
      final current = state.value;
      if (current != null) {
        final awaitingRestart = current
            .replaceFolder(folder)
            .afterConfirmedMutation(retain: folder);
        state = AsyncData(awaitingRestart);
        await _restart(awaitingRestart, generation);
      }
      return folder;
    } on Object catch (error, stackTrace) {
      _recordMutationFailure(
        error,
        stackTrace,
        operation: SavedPostOperation.renameFolder,
        diagnosticOperation: 'savedPosts.folders.renameFolder',
        reporter: reporter,
        dispatched: dispatched,
        generation: generation,
      );
      return null;
    }
  }

  Future<bool> delete(String id, {required bool deleteSaves}) async {
    final reporter = ref.read(errorReporterProvider);
    var dispatched = false;
    final generation = captureSavedPostAccountBoundary(ref);
    _clearMutationFailure();
    try {
      final repository = await ref.read(
        accountSavedPostRepositoryProvider(account).future,
      );
      dispatched = true;
      await repository.deleteFolder(id, deleteSaves: deleteSaves);
      if (!isSavedPostAccountBoundaryCurrent(ref, generation)) return false;
      ref
          .read(accountSavedPostStateProvider(account).notifier)
          .reconcileFolderDeletion(id, deleteSaves: deleteSaves);
      refreshLiveSavedPostListsAfterFolderDeletion(
        ref,
        folderKey: SavedPostListKey(
          account: account,
          scope: SavedPostScope.folder(id),
          sort: SavedPostSort.newest,
        ),
        deleteSaves: deleteSaves,
      );
      final current = state.value;
      if (current != null) {
        final awaitingRestart = current
            .removeFolder(id)
            .afterConfirmedMutation(deletedFolderId: id);
        state = AsyncData(awaitingRestart);
        await _restart(awaitingRestart, generation);
      }
      return true;
    } on Object catch (error, stackTrace) {
      _recordMutationFailure(
        error,
        stackTrace,
        operation: SavedPostOperation.deleteFolder,
        diagnosticOperation: 'savedPosts.folders.deleteFolder',
        reporter: reporter,
        dispatched: dispatched,
        generation: generation,
      );
      return false;
    }
  }

  Future<void> refresh() => _restart(
    state.value,
    captureSavedPostAccountBoundary(ref),
  );

  Future<void> _restart(
    SavedPostFolderListState? previous,
    int generation,
  ) async {
    final reporter = ref.read(errorReporterProvider);
    final revision = ++_readRevision;
    _restarting = true;
    var dispatched = false;
    try {
      final repository = await ref.read(
        accountSavedPostRepositoryProvider(account).future,
      );
      dispatched = true;
      final page = await repository.listFolders();
      if (!_isCurrentRead(generation, revision)) return;
      final latest = state.value ?? previous;
      state = AsyncData(
        latest == null
            ? SavedPostFolderListState.fromPage(page)
            : latest.restartPage(page),
      );
    } on Object catch (error, stackTrace) {
      if (!_isCurrentRead(generation, revision)) return;
      final latest = state.value ?? previous;
      if (latest != null && dispatched) {
        reportConsumedFailure(
          error,
          stackTrace,
          reporter: reporter,
          feature: 'SavedPosts',
          operation: 'savedPosts.folders.refresh',
          accountDid: account.did.value,
        );
      }
      state = latest == null
          ? AsyncError(error, stackTrace)
          : AsyncData(
              latest.copyWith(
                isLoadingMore: false,
                incrementalError: error,
              ),
            );
    } finally {
      if (revision == _readRevision) _restarting = false;
    }
  }

  bool _isCurrentRead(int generation, int revision) =>
      revision == _readRevision &&
      isSavedPostAccountBoundaryCurrent(ref, generation);

  void _clearMutationFailure() {
    final current = state.value;
    if (current == null || current.mutationFailure == null) return;
    state = AsyncData(current.copyWith(mutationFailure: null));
  }

  void _recordMutationFailure(
    Object error,
    StackTrace stackTrace, {
    required SavedPostOperation operation,
    required String diagnosticOperation,
    required ErrorReporter reporter,
    required bool dispatched,
    required int generation,
  }) {
    if (!isSavedPostAccountBoundaryCurrent(ref, generation)) return;
    if (dispatched) {
      reportConsumedFailure(
        error,
        stackTrace,
        reporter: reporter,
        feature: 'SavedPosts',
        operation: diagnosticOperation,
        accountDid: account.did.value,
        outcome: error is SavedPostFolderNameException
            ? DiagnosticOutcome.expected
            : DiagnosticOutcome.automatic,
      );
    }
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        mutationFailure: SavedPostFailure.from(error, operation: operation),
      ),
    );
  }
}
