import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/error/request_error_text.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import '../../domain/entities/providers_snapshot.dart';
import '../../domain/repositories/provider_repository.dart';
import '../datasources/provider_data_source.dart';
import '../models/provider_model.dart';

class ProviderRepositoryImpl implements ProviderRepository {
  final ProviderDataSource dataSource;
  final HiveService hiveService;

  final Edition edition;

  const ProviderRepositoryImpl(
    this.dataSource,
    this.hiveService, {
    this.edition = Edition.app,
  });

  @override
  Future<Result<ProvidersSnapshot>> getProviders() async {
    if (edition.store) {
      return const Success(ProvidersSnapshot(providers: [], fromCache: false));
    }
    try {
      final providers = await dataSource.getProviders();
      // Only overwrite the cache with a list that actually has something in
      // it — a backend that answers 200 with an empty array would otherwise
      // wipe the only copy we have to fall back on.
      if (providers.isNotEmpty) {
        await hiveService.saveCachedProviders(
          providers.map((p) => p.toJson()).toList(),
        );
      }
      return Success(ProvidersSnapshot(providers: providers, fromCache: false));
    } catch (e) {
      final cached = _readCache();
      if (cached.isEmpty) return Failure(Exception(requestErrorText(e)));
      return Success(
        ProvidersSnapshot(
          providers: cached,
          fromCache: true,
          cachedAt: hiveService.getCachedProvidersAt(),
        ),
      );
    }
  }

  /// The last list the backend gave us, re-filtered for who is asking now.
  ///
  /// The cached blob is a photograph of one answer, and which sources were in
  /// that answer was decided by the `X-Sozo-Adult` header the server saw at
  /// the time — not by the setting as it stands today. So the cache cannot be
  /// handed back verbatim: it goes stale in both directions, and both are
  /// wrong in a way a viewer reads as the feature being broken.
  ///
  /// Fetched with 18+ off, then switched on: the adult sources are missing
  /// from Sources with the switch plainly on and nothing said about why —
  /// "ayrim holatlarda ishlamayapti", resolved by a pull-to-refresh, which is
  /// why it looks intermittent. It only bites when the fetch actually fails
  /// (the 8 s budget in ProviderBloc, a dropped request, a 5xx), since any
  /// 200 overwrites the cache.
  ///
  /// Fetched with 18+ on, then off — or a Kids profile opened on the same
  /// device — and the adult sources are listed to someone who did not ask for
  /// them. That direction matters more than the first.
  ///
  /// Only the second direction can be repaired here, and it is repaired: a
  /// list written while 18+ was on is filtered back down for a viewer who has
  /// it off. The first cannot be — a cache that never held the adult sources
  /// cannot produce them offline — so that case stays as it is, short by nine
  /// entries until the next successful fetch, which is the honest outcome.
  ///
  /// `nsfw` already rides along in the stored JSON (provider_model.dart:74),
  /// so the filter costs nothing but was never applied.
  List<ProviderModel> _readCache() {
    try {
      final adult = hiveService.showAdultContent;
      return hiveService
          .getCachedProviders()
          .map(ProviderModel.fromJson)
          .where((p) => p.id.trim().isNotEmpty)
          .where((p) => adult || !p.nsfw)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
