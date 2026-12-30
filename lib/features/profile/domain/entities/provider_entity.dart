class ExtractorRef {
  final String name;
  final int version;
  final String scope;
  final String url;

  const ExtractorRef({
    required this.name,
    required this.version,
    required this.scope,
    required this.url,
  });
}

class ProviderEntity {
  final String id;
  final String name;
  final String image;
  final String url;
  final String description;
  final List<String> domains;
  final String mode;
  final String category;
  final bool requiresCfBypass;

  /// The source can be browsed but nothing on it will play.
  ///
  /// Set by the backend when a provider's media has gone away at the source
  /// while its catalog still answers — mochitv, whose storage stopped serving,
  /// is the current case. Surfacing it means a user learns the source is
  /// read-only from the list, instead of by tapping an episode and watching a
  /// player fail.
  final bool browseOnly;

  /// Why [browseOnly] is set, in the user's language. Backend-supplied.
  final String? browseOnlyReason;

  final bool nsfw;

  /// Source language, as the ecosystem reports it: an ISO code (`en`, `fr`,
  /// `pt-BR`) or the literal `all` for a source that is not language-specific.
  /// Empty when the ecosystem does not say — CloudStream's lazy metadata is the
  /// current case.
  ///
  /// Carried on the entity rather than looked up on demand because it is the
  /// only thing that tells a French user which of the 252 installed anime
  /// sources are theirs. It used to be emitted by every host and then dropped
  /// on the floor in `ProviderModel.fromJson`.
  final String lang;

  /// Which repository this source was installed from, when it came from one.
  ///
  /// Empty for Sozo's own providers and for the catalogues, which have no repo
  /// to belong to. Every extension ecosystem has one and every host already
  /// reported it — it was being written straight into [description] and read
  /// nowhere, so a user with six CloudStream repos installed had no way to ask
  /// which of two hundred sources came from which.
  ///
  /// The url, not a display name: the url is what the index is keyed by and the
  /// only thing that is stable. Whatever shows it is responsible for shortening
  /// it — see `repoLabel`.
  final String repo;

  final ExtractorRef? extractor;

  /// The CloudStream plugin this source was registered by. Empty for every
  /// other kind.
  final String internalName;

  const ProviderEntity({
    required this.id,
    required this.name,
    required this.image,
    required this.url,
    required this.description,
    required this.domains,
    this.repo = '',
    this.mode = 'server',
    this.category = 'other',
    this.requiresCfBypass = false,
    this.browseOnly = false,
    this.browseOnlyReason,
    this.nsfw = false,
    this.lang = '',
    this.extractor,
    this.internalName = '',
  });

  /// The id the server's health report knows this source by.
  ///
  /// The same as [id] except for CloudStream: `cs:` is the MainAPI name, which
  /// exists only once the plugin has loaded, so the server can key its verdict
  /// only by the plugin's internal name.
  String get healthKey => id.startsWith('cs:') && internalName.isNotEmpty
      ? 'csp:$internalName'
      : id;

  /// Normalised for comparison: `pt-BR` and `pt-br` are the same language, and
  /// a source tagged `all` belongs to every selection rather than to none.
  String get langKey => lang.trim().toLowerCase();

  bool get isAllLanguages => langKey == 'all';

  /// Whether this provider can serve content with the backend unreachable.
  ///
  /// Only the on-device plugin hosts qualify: CloudStream (`cs:`), Aniyomi
  /// (`an:`) and Manga (`mn:`) resolve entirely through their platform
  /// channels. Everything else needs the API — server providers obviously, but
  /// also JS `hybrid`/`client` providers, because [ExtractorRunner] fetches
  /// `/extractors/runtime` from our backend before it can run any extractor.
  bool get isServerIndependent =>
      id.startsWith('cs:') ||
      id.startsWith('an:') ||
      id.startsWith('mn:') ||
      id.startsWith('my:') ||
      id.startsWith('jf:') ||
      id.startsWith('st:') ||
      id.startsWith('ia:');

  /// The Internet Archive comes with the app, so it is always in the list. An
  /// outage or a change of mode must not move anybody onto it.
  bool get isOnlyPickedByHand => id.startsWith('ia:');

  bool get scopesResolveMedia =>
      extractor != null &&
      (extractor!.scope == 'all' || extractor!.scope == 'resolveMedia');

  bool get scopesAll => extractor != null && extractor!.scope == 'all';
}
