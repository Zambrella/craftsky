import 'package:craftsky_app/home/models/home_feed_definition.dart';
import 'package:craftsky_app/home/models/home_feed_preferences.dart';
import 'package:craftsky_app/projects/providers/preferred_project_crafts_provider.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/observability/consumed_failure.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final homeFeedCatalogProvider = Provider<List<HomeFeedDefinition>>(
  (ref) => [
    if (ref.watch(isGuestBrowsingProvider))
      const HomeFeedDefinition.allCrafts()
    else ...[
      const HomeFeedDefinition.following(),
      const HomeFeedDefinition.extendedNetwork(),
    ],
    const HomeFeedDefinition.challenges(),
    for (final craft in ref.watch(preferredProjectCraftsProvider))
      HomeFeedDefinition.project(craft),
  ],
);

typedef HomeFeedPreferencesState = ({
  HomeFeedPreferences preferences,
  bool saving,
});

enum HomeFeedSaveResult { saved, conflict, failed, skipped }

// Riverpod infers the concrete family type.
// ignore: specify_nonobvious_property_types
final homeFeedPreferencesProvider = AsyncNotifierProvider.autoDispose
    .family<
      HomeFeedPreferencesController,
      HomeFeedPreferencesState,
      MemberBrowsingContext
    >(HomeFeedPreferencesController.new);

final activeHomeFeedPreferencesProvider =
    Provider<AsyncValue<HomeFeedPreferencesState>?>((ref) {
      final browsing = ref.watch(browsingContextProvider);
      return switch (browsing) {
        BrowsingLoading() => const AsyncLoading(),
        GuestBrowsingContext() => null,
        MemberBrowsingContext() => ref.watch(
          homeFeedPreferencesProvider(browsing),
        ),
      };
    });

class HomeFeedPreferencesController
    extends AsyncNotifier<HomeFeedPreferencesState> {
  new(this._browsing);

  static const _path = '/v1/home/feed-preferences';
  final MemberBrowsingContext _browsing;

  @override
  Future<HomeFeedPreferencesState> build() => unwrapApi(() async {
    final dio = await ref.watch(
      accountDioProvider(_browsing.lease.session.account).future,
    );
    if (!_isCurrent) throw const ApiCanceled();
    final response = await dio.get<Map<String, dynamic>>(_path);
    if (!_isCurrent) throw const ApiCanceled();
    return (
      preferences: HomeFeedPreferences.fromJson(response.data!),
      saving: false,
    );
  });

  Future<HomeFeedSaveResult> save(HomeFeedPreferences preferences) async {
    final previous = state.value;
    if (!_isCurrent ||
        state.isLoading ||
        state.hasError ||
        previous == null ||
        previous.saving ||
        preferences.revision != previous.preferences.revision) {
      return HomeFeedSaveResult.skipped;
    }
    final reporter = ref.read(errorReporterProvider);
    state = AsyncData((preferences: previous.preferences, saving: true));
    try {
      final saved = await unwrapApi(() async {
        final dio = await ref.read(
          accountDioProvider(_browsing.lease.session.account).future,
        );
        if (!_isCurrent) throw const ApiCanceled();
        final response = await dio.put<Map<String, dynamic>>(
          _path,
          data: preferences.toJson(),
        );
        return HomeFeedPreferences.fromJson(response.data!);
      });
      if (!_isCurrent) return HomeFeedSaveResult.skipped;
      state = AsyncData((preferences: saved, saving: false));
      return HomeFeedSaveResult.saved;
    } on Object catch (error, stack) {
      if (error case ApiBadRequest(
        code: 'home_feed_preferences_conflict',
        details: ApiFailureDetails(statusCode: 409),
      )) {
        // Keep the stale layout read-only until the latest revision arrives.
        if (_isCurrent) ref.invalidateSelf();
        return HomeFeedSaveResult.conflict;
      }
      if (_isCurrent) state = AsyncData(previous);
      reportConsumedFailure(
        error,
        stack,
        reporter: reporter,
        feature: 'Home',
        operation: 'home.feed_preferences_save',
        accountDid: _browsing.viewerDid,
      );
      return HomeFeedSaveResult.failed;
    }
  }

  bool get _isCurrent =>
      ref.mounted && ref.read(browsingContextProvider) == _browsing;
}
