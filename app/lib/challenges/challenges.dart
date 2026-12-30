import 'dart:async';

import 'package:craftsky_app/home/models/home_feed_definition.dart';
import 'package:craftsky_app/projects/providers/preferred_project_crafts_provider.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef ChallengeData = Map<String, dynamic>;
final validChallengeSlug = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');

Duration remaining(ChallengeData event, String now) =>
    DateTime.parse(event['endsAt'] as String).difference(DateTime.parse(now));

void expire(Ref ref, Duration delay) {
  final timer = Timer(delay, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
}

// Let Riverpod infer the auto-dispose provider type from its factory.
// ignore: specify_nonobvious_property_types
final activeChallengesProvider =
    FutureProvider.autoDispose<List<HomeFeedDefinition>>((ref) async {
      ref.watch(profileCraftsProvider);
      final client = ref.watch(dioProvider);
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      final tabs = <String, HomeFeedDefinition>{};
      String? cursor;
      final seen = <String>{};
      Duration? next;
      final elapsed = Stopwatch()..start();
      do {
        final start = elapsed.elapsed;
        final data = (await unwrapApi(
          () => client.get<ChallengeData>(
            '/v1/challenges',
            cancelToken: cancel,
            queryParameters: {'limit': 20, 'cursor': ?cursor},
          ),
        )).data!;
        if (!ref.mounted) return [];
        for (final row in (data['items'] as List).cast<ChallengeData>()) {
          final slug = row['slug'] as String;
          final end = start + remaining(row, data['serverTime'] as String);
          if (next == null || end < next) next = end;
          tabs[slug] = HomeFeedDefinition.challenges(
            slug: slug,
            name: row['shortName'] as String,
            iconSvg: row['iconSvg'] as String?,
          );
        }
        cursor = data['cursor'] as String?;
        if (cursor != null && !seen.add(cursor)) throw const FormatException();
      } while (cursor != null);
      if (next != null) expire(ref, next - elapsed.elapsed);
      return tabs.values.toList();
    });

// Anonymous detail is independent of both the viewer's profile and discovery.
// ignore: specify_nonobvious_property_types
final challengeDetailProvider = FutureProvider.autoDispose
    .family<ChallengeData?, String>((ref, slug) async {
      ref.watch(browsingContextProvider);
      if (!validChallengeSlug.hasMatch(slug)) return null;
      final elapsed = Stopwatch()..start();
      final client = ref.watch(anonymousDioProvider);
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      try {
        final data = (await unwrapApi(
          () => client.get<ChallengeData>(
            '/v1/public/challenges/$slug',
            cancelToken: cancel,
          ),
        )).data!;
        if (ref.mounted && data['status'] == 'active') {
          final delay =
              remaining(data, data['serverTime'] as String) - elapsed.elapsed;
          expire(ref, delay);
          if (delay <= Duration.zero) return {...data, 'status': 'ended'};
        }
        return data;
      } on ApiBadRequest catch (e) {
        if (e.details.statusCode == 404 || e.code == 'challenge_not_found') {
          return null;
        }
        rethrow;
      }
    });
ChallengeData challengeCriteria(String tag) => {
  'v': 1,
  'postType': 'projects',
  'hashtags': [tag],
  'sort': 'chronological',
};
