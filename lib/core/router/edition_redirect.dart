import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/domain/entities/episodes_args.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/presentation/pages/actor_page.dart';
import 'package:soplay/features/home/domain/entities/view_all.dart';
import 'package:soplay/features/manga/domain/entities/reader_args.dart';

/// Where a navigation goes instead when this build does not have what it asks
/// for, or null to let it through. Links, notifications, restored pages and
/// saved lists all pass here, so an address from another build stops here too.
String? editionRedirect(Edition edition, Uri uri, Object? extra) {
  if (edition.full || uri.path == Edition.unavailablePath) return null;
  final provider = switch (extra) {
    DetailArgs(:final provider) => provider,
    EpisodesArgs(:final provider) => provider,
    PlayerArgs(:final provider) => provider,
    ReaderArgs(:final provider) => provider,
    ViewAllEntity(:final provider) => provider,
    ActorArgs(:final provider) => provider,
    _ => uri.queryParameters['provider'],
  }?.trim();
  final known =
      provider == null || provider.isEmpty || edition.allowsProvider(provider);
  final webAddressAsFile =
      extra is PlayerArgs &&
      provider == 'local' &&
      (extra.movieUrl ?? '').startsWith(RegExp('https?:'));
  return known && !webAddressAsFile && edition.allowsRoute(uri.path)
      ? null
      : Edition.unavailablePath;
}
