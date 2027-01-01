/// Set by `--dart-define=SOZO_STORE=true` and by nothing else: the edition is
/// fixed when the app is compiled. Test this constant directly where the code
/// behind it should not be in the binary at all.
const bool kStoreEdition = bool.fromEnvironment('SOZO_STORE');

/// Why a request was not sent: what it asks for is not in this build.
class NotInEdition {
  const NotInEdition();
}

/// What this build of the app contains.
///
/// The full build answers yes to everything. The App Store build knows only
/// the lawful places listed here, and refuses any id, route, link or server
/// path it does not know.
class Edition {
  const Edition({required this.store});

  static const Edition app = Edition(store: kStoreEdition);

  final bool store;

  bool get full => !store;

  static const String archiveId = 'ia:archive';
  static const String unavailablePath = '/unavailable';

  static const String _catalogueId = 'cat:tmdb';
  static const List<String> _providerPrefixes = ['jf:', 'ia:', 'cat:'];
  static const String _deviceFile = 'local';

  bool allowsProvider(String? id) =>
      full ||
      id != null && (id == _deviceFile || _providerPrefixes.any(id.startsWith));

  /// Whether a title of [id] may offer Play. In the store build a catalogue
  /// only describes its titles.
  bool plays(String id) => full || !id.startsWith('cat:');

  /// The rows of a saved or synced list this build can open. The rest stay
  /// stored, because the account is shared with builds that can.
  List<T> only<T>(List<T> items, String? Function(T) provider) => full
      ? items
      : [
          for (final item in items)
            if (allowsProvider(provider(item))) item,
        ];

  /// [saved], unless this build has no such source.
  String providerOr(String saved, {required String fullDefault}) {
    if (full) return saved.isEmpty ? fullDefault : saved;
    return allowsProvider(saved) ? saved : _catalogueId;
  }

  /// The source the store build opens on: what the person picked while it is
  /// still there, then the Internet Archive, then a catalogue, which needs no
  /// source at all.
  String startOn(String picked, Iterable<String> available) {
    if (picked.startsWith('cat:') || available.contains(picked)) return picked;
    return available.contains(archiveId) ? archiveId : _catalogueId;
  }

  static const Set<String> _closedRoutes = {
    '/cross-search',
    '/torrents',
    '/live-tv',
    '/desktop-share',
    '/providers',
    '/discord',
    '/link-tv',
    '/tv-remote',
    '/trivia',
  };

  bool allowsRoute(String path) => full || !_under(path, _closedRoutes);

  static const Set<String> _closedTabs = {'shorts', 'liveTv', 'buff'};

  bool allowsTab(String name) => full || !_closedTabs.contains(name);

  bool allowsRail(String id) => full || id != 'live_tv';

  /// `/contents` is where the server keeps its own sources, so only the calls
  /// under it that have nothing to do with them are named.
  static const Set<String> _openApi = {
    '/achievements',
    '/anilist',
    '/auth',
    '/catalogue',
    '/comments',
    '/contents/recap',
    '/contents/trailer',
    '/follows',
    '/mal',
    '/notifications',
    '/progress',
    '/reactions',
    '/reports',
    '/social',
    '/streak',
    '/support',
    '/tmdb',
    '/trakt',
    '/watch-party',
  };

  static const Set<String> _closedApi = {
    '/auth/device/approve',
    '/auth/device/code',
    '/auth/device/token',
  };

  bool allowsApi(String path) =>
      full || _under(path, _openApi) && !_under(path, _closedApi);

  static bool _under(String path, Set<String> roots) =>
      roots.any((r) => path == r || path.startsWith('$r/'));
}
