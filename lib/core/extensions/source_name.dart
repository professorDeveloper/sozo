import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';

/// What the sources are called today, by id. Tells when a name changed.
class SourceNames extends ChangeNotifier {
  static SourceNames shared = SourceNames();

  Map<String, String>? _names;
  Map<String, String>? _lastRun;

  /// Whether this run has had the list of sources yet.
  bool get isListed => _names != null;

  /// An [offline] list can be short of the backend's sources, which are not
  /// gone: they keep the names they had.
  void take(Iterable<ProviderEntity> sources, {bool offline = false}) {
    final names = {
      if (offline) ...(_names ?? _remembered()),
      for (final source in sources)
        if (source.name.trim().isNotEmpty) source.id: source.name.trim(),
    };
    if (mapEquals(names, _names)) return;
    _names = names;
    _lastRun = const {};
    notifyListeners();
  }

  String? operator [](String id) =>
      (_names ?? (_lastRun ??= _remembered()))[id];

  /// The backend's sources as the run before left them.
  static Map<String, String> _remembered() {
    if (!Hive.isBoxOpen(AppConstants.settingsBox)) return const {};
    final raw = Hive.box(
      AppConstants.settingsBox,
    ).get(AppConstants.cachedProvidersKey);
    if (raw is! String) return const {};
    try {
      return {
        for (final source in jsonDecode(raw) as List)
          if (source case {
            'id': final String id,
            'name': final String name,
          } when name.trim().isNotEmpty)
            id: name.trim(),
      };
    } catch (_) {
      return const {};
    }
  }
}

/// What a person calls the source kept as [id]: its name today, then [saved],
/// the name kept with the title, then what the id itself says.
///
/// Empty while the sources are still being listed and nothing better is known,
/// so that no screen shows one name and then another.
String sourceName(String id, {String? saved}) {
  final key = id.trim();
  if (key.isEmpty) return '';
  if (Catalogue.fromId(key) case final shelf?) return shelf.labelKey.tr();
  if (SourceNames.shared[key] case final today?) return today;
  // Where no name was known, the id was kept in its place.
  final kept = saved?.trim() ?? '';
  if (kept.isNotEmpty && kept != key) return kept;
  if (_spelled(key) case final word?) return word;
  return SourceNames.shared.isListed ? 'sources.gone'.tr() : '';
}

/// A CloudStream id and one of Sozo's own are words. The rest are an
/// extension's number, a server's hash or an addon's address.
String? _spelled(String id) {
  if (id.startsWith('jf:')) return 'sources.eco_jellyfin'.tr();
  if (id.startsWith('st:')) return 'sources.eco_stremio'.tr();
  if (id.startsWith('ia:')) return 'sources.eco_archive'.tr();
  final word = id.replaceFirst(RegExp('^(?:[a-z]{2}:|zx-)'), '').trim();
  if (!RegExp(r'\p{L}{2}', unicode: true).hasMatch(word) ||
      RegExp(r'^[0-9a-f-]{12,}$').hasMatch(word) ||
      word.contains('://')) {
    return null;
  }
  return word.replaceFirstMapped(
    RegExp(r'^\p{Ll}', unicode: true),
    (m) => m[0]!.toUpperCase(),
  );
}

/// [sourceName], drawn again when the list of sources comes in.
class SourceName extends StatelessWidget {
  const SourceName(this.id, {super.key, this.saved, required this.builder});

  final String id;
  final String? saved;
  final Widget Function(BuildContext context, String name) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: SourceNames.shared,
    builder: (context, _) => builder(context, sourceName(id, saved: saved)),
  );
}
