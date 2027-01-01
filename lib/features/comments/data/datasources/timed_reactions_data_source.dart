import 'package:dio/dio.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/features/comments/domain/timed_reactions.dart';

class TimedReactionsDataSource {
  const TimedReactionsDataSource({
    required this.dio,
    this.emojiOnly = kStoreEdition,
  });

  final Dio dio;

  /// The App Store build shows no strangers' words over a film: there is
  /// nobody to report or block there.
  final bool emojiOnly;

  Future<ReactionTimeline> fetch({
    required String provider,
    required String contentUrl,
    required String episodeKey,
  }) async {
    final res = await dio.get(
      '/reactions',
      queryParameters: {
        'provider': provider,
        'contentUrl': contentUrl,
        'episodeKey': episodeKey,
      },
    );
    final data = res.data;
    if (data is! Map) return ReactionTimeline.empty;
    final timeline = ReactionTimeline.fromJson(data.cast<String, dynamic>());
    return emojiOnly ? timeline.emojiOnly() : timeline;
  }

  Future<void> post({
    required String provider,
    required String contentUrl,
    required String episodeKey,
    required int atSec,
    required String kind,
    required String value,
  }) async {
    await dio.post(
      '/reactions',
      data: {
        'provider': provider,
        'contentUrl': contentUrl,
        'episodeKey': episodeKey,
        'atSec': atSec,
        'kind': kind,
        'value': value,
      },
    );
  }
}
