import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/automation/domain/prefetch_slot.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';

/// The stream Continue would play, looked up while the title page is still
/// being read and handed to the player when it opens.
class PreparedStream {
  PreparedStream({
    required ResolveMediaUseCase resolve,
    required bool Function() enabled,
    required Future<bool> Function() unmetered,
    DateTime Function()? now,
  }) : _resolve = resolve,
       _enabled = enabled,
       _unmetered = unmetered,
       _slot = PrefetchSlot(ttl: _keep, now: now);

  /// Shorter than the player's own: nobody has said they will press Play.
  static const Duration _keep = Duration(minutes: 5);

  final ResolveMediaUseCase _resolve;
  final bool Function() _enabled;
  final Future<bool> Function() _unmetered;
  final PrefetchSlot<MediaResolveEntity> _slot;

  static String _key(String provider, String ref, String? lang) =>
      '$provider|$ref|${lang ?? ''}';

  Future<void> prepare({
    required String provider,
    required String ref,
    String? lang,
  }) async {
    if (ref.isEmpty || !_enabled() || !await _unmetered()) return;
    await _slot.fill(_key(provider, ref, lang), () async {
      final result = await _resolve(ref: ref, provider: provider, lang: lang);
      return result is Success<MediaResolveEntity> &&
              result.value.videoUrl.isNotEmpty
          ? result.value
          : null;
    });
  }

  /// Here already, so that taking it takes no time.
  bool isReady({required String provider, required String ref, String? lang}) =>
      _slot.holds(_key(provider, ref, lang));

  /// Waits for a lookup of the same thing that is still under way.
  Future<MediaResolveEntity?> take({
    required String provider,
    required String ref,
    String? lang,
  }) => _slot.take(_key(provider, ref, lang));
}

/// Which of the languages an episode comes in to ask the source for.
String? languageToResolve(EpisodeEntity episode, String? preferred) {
  final offered = episode.availableLangs;
  if (offered.isEmpty) return null;
  if (preferred != null && offered.contains(preferred)) return preferred;
  return offered.contains(subtitledLang) ? subtitledLang : offered.first;
}

const String subtitledLang = 'sub';
