import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_operation_canceled.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/scheduled_posts/models/scheduled_post.dart';
import 'package:craftsky_app/scheduled_posts/providers/scheduled_post_repository_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'scheduled_posts_provider.g.dart';

final class ScheduledPostListState {
  new(List<ScheduledPostSummary> items)
    : items = List.unmodifiable(_sortAndDeduplicate(items));

  final List<ScheduledPostSummary> items;

  @override
  String toString() => 'ScheduledPostListState [REDACTED]';
}

@riverpod
class ScheduledPosts extends _$ScheduledPosts {
  @override
  Future<ScheduledPostListState> build(AccountKey account) async {
    final ownership = _captureOwnership(account);
    final repository = await ref.watch(
      accountScheduledPostRepositoryProvider(account).future,
    );
    if (!ownership.isCurrent) throw AccountOperationCanceled();
    final result = ScheduledPostListState(await repository.list());
    if (!ownership.isCurrent) throw AccountOperationCanceled();
    return result;
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    try {
      await future;
    } on Object {
      // The provider exposes the load error to the list's retry UI.
    }
  }

  ActiveAccountOperation _captureOwnership(AccountKey account) {
    final operation = ActiveAccountOperation.capture(ref);
    final ownership = operation.ownership;
    if (ownership != null && ownership.session.account != account) {
      throw AccountOperationCanceled();
    }
    return operation;
  }
}

List<ScheduledPostSummary> _sortAndDeduplicate(
  List<ScheduledPostSummary> items,
) {
  final byID = <String, ScheduledPostSummary>{};
  for (final item in items) {
    byID[item.id] = item;
  }
  final result = byID.values.toList()
    ..sort((a, b) => a.scheduledAt.utc.compareTo(b.scheduledAt.utc));
  return result;
}
