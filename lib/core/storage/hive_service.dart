import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../constants/app_constants.dart';
import '../edition/edition.dart';
import '../native/player_controls_style.dart';
import '../player/quality_preference.dart';
import 'profile_scope.dart';
import '../subtitles/subtitle_languages.dart';
import '../../features/auth/data/models/user_model.dart';
import '../../features/home/domain/home_rail.dart';
import '../../features/onboarding/domain/taste_profile.dart';
import '../../features/detail/domain/entities/subtitle_style.dart';

class HiveService {
  HiveService({this.edition = Edition.app});

  final Edition edition;

  final Box _authBox = Hive.box(AppConstants.authBox);
  final Box _settingsBox = Hive.box(AppConstants.settingsBox);

  String? getToken() => _authBox.get(AppConstants.accessTokenKey);
  String? getRefreshToken() => _authBox.get(AppConstants.refreshTokenKey);

  UserModel? getUser() {
    final raw = _authBox.get(AppConstants.userKey);
    if (raw == null) return null;
    return UserModel.fromJson(
      jsonDecode(raw as String) as Map<String, dynamic>,
    );
  }

  Future<void> saveAuth({
    required String accessToken,
    required String refreshToken,
    required UserModel user,
  }) async {
    await saveTokens(accessToken: accessToken, refreshToken: refreshToken);
    await _authBox.put(AppConstants.userKey, jsonEncode(user.toJson()));
  }

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _authBox.put(AppConstants.accessTokenKey, accessToken);
    await _authBox.put(AppConstants.refreshTokenKey, refreshToken);
  }

  Future<void> saveUser(UserModel user) async {
    await _authBox.put(AppConstants.userKey, jsonEncode(user.toJson()));
  }

  Future<void> clearAuth() async {
    await _authBox.delete(AppConstants.accessTokenKey);
    await _authBox.delete(AppConstants.refreshTokenKey);
    await _authBox.delete(AppConstants.userKey);
  }

  bool get isLoggedIn => getToken()?.isNotEmpty == true;

  String getBridgeUrl() =>
      _settingsBox.get('desktop_bridge_url', defaultValue: '') as String;
  Future<void> setBridgeUrl(String url) =>
      _settingsBox.put('desktop_bridge_url', url.trim());

  String? getAniListToken() => _authBox.get(AppConstants.aniListTokenKey);
  bool get isAniListConnected => getAniListToken() != null;

  Future<void> saveAniListToken(String token) async =>
      _authBox.put(AppConstants.aniListTokenKey, token);

  Future<void> clearAniListToken() async =>
      _authBox.delete(AppConstants.aniListTokenKey);

  /// The linked AniList account as JSON. Cached beside the token so a screen
  /// can say "connected as X" while offline, instead of showing a bare
  /// "connected" that tells the user nothing about which account.
  String? getAniListViewer() => _authBox.get(AppConstants.aniListViewerKey);

  Future<void> saveAniListViewer(String json) async =>
      _authBox.put(AppConstants.aniListViewerKey, json);

  Future<void> clearAniListViewer() async =>
      _authBox.delete(AppConstants.aniListViewerKey);

  String? getMalToken() => _authBox.get(AppConstants.malTokenKey);
  bool get isMalConnected => getMalToken() != null;

  Future<void> saveMalToken(String token) async =>
      _authBox.put(AppConstants.malTokenKey, token);

  Future<void> clearMalToken() async =>
      _authBox.delete(AppConstants.malTokenKey);

  /// The linked MyAnimeList account as JSON — the MAL counterpart of
  /// [getAniListViewer], and cached for the same reason.
  String? getMalViewer() => _authBox.get(AppConstants.malViewerKey);

  Future<void> saveMalViewer(String json) async =>
      _authBox.put(AppConstants.malViewerKey, json);

  Future<void> clearMalViewer() async =>
      _authBox.delete(AppConstants.malViewerKey);

  String getCurrentProvider() {
    final saved =
        _settingsBox.get(AppConstants.currentProviderKey, defaultValue: '')
            as String;

    return edition.providerOr(
      saved,
      fullDefault: AppConstants.defaultProviderId,
    );
  }

  /// The source this person chose, or empty when none was chosen or this
  /// build does not have it.
  String get pickedProvider {
    final saved = _settingsBox.get(AppConstants.currentProviderKey);
    return saved is String && edition.allowsProvider(saved) ? saved : '';
  }

  /// Fires whenever the current source changes, whoever changed it.
  ///
  /// [ProviderBloc] is registered as a FACTORY, so there is no single live
  /// instance to dispatch a `ProviderSelect` to from outside the widget tree —
  /// and three places did the only thing left to them and wrote the id
  /// straight into Hive: the Shorts tab (twice, since a short may carry its
  /// provider or have to fetch it) and the deep-link handler. The source
  /// changed app-wide and nothing was told: the picker chip still named the
  /// old source, Home was not reloaded, and the Search tab kept the previous
  /// source's genre grid — whose tiles then browsed the NEW source with the
  /// OLD source's slugs.
  ///
  /// So the notification lives at the write, where it cannot be forgotten.
  final ValueNotifier<String> currentProviderChanged = ValueNotifier<String>(
    '',
  );

  /// The source last picked in each mode, by mode id — Watch, Manga,
  /// Novels. Switching mode and back landed on the mode's first source
  /// (VidAPI) instead of the CloudStream source the viewer had left it on.
  String? providerForMode(String modeId) {
    final raw = _settingsBox.get(AppConstants.modeProvidersKey);
    if (raw is! Map) return null;
    final id = raw[modeId];
    return id is String && id.isNotEmpty && edition.allowsProvider(id)
        ? id
        : null;
  }

  Future<void> rememberProviderForMode(String modeId, String providerId) async {
    if (providerId.isEmpty) return;
    final raw = _settingsBox.get(AppConstants.modeProvidersKey);
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    if (map[modeId] == providerId) return;
    map[modeId] = providerId;
    await _settingsBox.put(AppConstants.modeProvidersKey, map);
  }

  Future<void> saveCurrentProvider(String providerId) async {
    final before = getCurrentProvider();
    await _settingsBox.put(AppConstants.currentProviderKey, providerId);
    // Only a real change, so a re-save of the same id does not reload
    // everything for nothing.
    if (before != providerId) currentProviderChanged.value = providerId;
  }

  String getPreOutageProvider() {
    return _settingsBox.get(
      AppConstants.preOutageProviderKey,
      defaultValue: '',
    );
  }

  Future<void> savePreOutageProvider(String providerId) async {
    await _settingsBox.put(AppConstants.preOutageProviderKey, providerId);
  }

  Future<void> clearPreOutageProvider() async {
    await _settingsBox.delete(AppConstants.preOutageProviderKey);
  }

  List<Map<String, dynamic>> getCachedProviders() {
    final raw = _settingsBox.get(AppConstants.cachedProvidersKey);
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// When [getCachedProviders] was written, so the UI can say how stale it is.
  DateTime? getCachedProvidersAt() {
    final raw = _settingsBox.get(AppConstants.cachedProvidersAtKey);
    if (raw is! int) return null;
    return DateTime.fromMillisecondsSinceEpoch(raw);
  }

  Future<void> saveCachedProviders(List<Map<String, dynamic>> providers) async {
    await _settingsBox.put(
      AppConstants.cachedProvidersKey,
      jsonEncode(providers),
    );
    await _settingsBox.put(
      AppConstants.cachedProvidersAtKey,
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  List<String> getFavoriteProviders() {
    return (_settingsBox.get('favorite_providers') as List?)
            ?.map((e) => e.toString())
            .toList() ??
        <String>[];
  }

  bool isFavoriteProvider(String id) => getFavoriteProviders().contains(id);

  /// Source languages the user reads/watches in, most-wanted first.
  ///
  /// Empty is the shipped default and means "no preference" — every list then
  /// behaves exactly as it did before this setting existed. It is deliberately
  /// NOT seeded from the app locale: the UI language and the language someone
  /// watches anime in are routinely different, and guessing wrong silently
  /// hides sources.
  ///
  /// Order carries meaning. The extension ecosystems publish one source per
  /// language for the big aggregators — MangaDex ships 45 entries all called
  /// "MangaDex" — and only one of them can hold a given name in the picker.
  /// This list is what decides which, replacing a hard-coded "English, then
  /// `all`, then whatever" that no French or Spanish user ever agreed to.
  List<String> getProviderLanguages() {
    return (_settingsBox.get('provider_languages') as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
  }

  Future<void> setProviderLanguages(List<String> codes) =>
      _settingsBox.put('provider_languages', codes);

  Future<void> toggleFavoriteProvider(String id) async {
    final list = getFavoriteProviders();
    if (list.contains(id)) {
      list.remove(id);
    } else {
      list.add(id);
    }
    await _settingsBox.put('favorite_providers', list);
  }

  /// Sources the viewer put away: installed, but in no list and asked by no
  /// search. Titles saved from one still open.
  Set<String> getHiddenProviders() {
    final raw = _settingsBox.get(ProfileScope.key('hidden_providers'));
    return {if (raw is List) ...raw.map((e) => e.toString())};
  }

  Future<void> setProviderHidden(String id, bool hidden) async {
    final ids = getHiddenProviders();
    if (!(hidden ? ids.add(id) : ids.remove(id))) return;
    await _settingsBox.put(ProfileScope.key('hidden_providers'), ids.toList());
  }

  List<String> getCrossSearchProviders() {
    return (_settingsBox.get('cross_search_providers') as List?)
            ?.map((e) => e.toString())
            .toList() ??
        <String>[];
  }

  Future<void> setCrossSearchProviders(List<String> ids) async {
    await _settingsBox.put('cross_search_providers', ids);
  }

  /// Which source a catalogue title was found on, keyed by catalogue id and
  /// the title's id there. Local on purpose: what somebody looks up stays on
  /// their phone.
  String? getCatalogueLink(String key) {
    final raw = _settingsBox.get(AppConstants.catalogueLinksKey);
    if (raw is! Map) return null;
    final v = raw[key];
    return v is String && v.isNotEmpty ? v : null;
  }

  Map<String, String> get catalogueLinks {
    final raw = _settingsBox.get(AppConstants.catalogueLinksKey);
    return {
      if (raw is Map)
        for (final e in raw.entries) e.key.toString(): e.value.toString(),
    };
  }

  Future<void> setCatalogueLink(String key, String? value) async {
    final map = catalogueLinks;
    if (value == null) {
      map.remove(key);
    } else {
      map[key] = value;
    }
    await _settingsBox.put(AppConstants.catalogueLinksKey, map);
  }

  List<Map<String, dynamic>> getFollowedRaw() {
    final raw = _settingsBox.get(ProfileScope.key('followed_titles'));
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      } catch (_) {}
    }
    return <Map<String, dynamic>>[];
  }

  Future<void> setFollowedRaw(List<Map<String, dynamic>> items) async {
    await _settingsBox.put(
      ProfileScope.key('followed_titles'),
      jsonEncode(items),
    );
  }

  String getOpenSubtitlesKey() {
    return _settingsBox.get(AppConstants.openSubtitlesKeyKey, defaultValue: '');
  }

  Future<void> saveOpenSubtitlesKey(String key) async {
    await _settingsBox.put(AppConstants.openSubtitlesKeyKey, key.trim());
  }

  bool get hasSeenShortsRefreshShowcase {
    return _settingsBox.get(
          AppConstants.shortsRefreshShowcaseSeenKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> markShortsRefreshShowcaseSeen() async {
    await _settingsBox.put(AppConstants.shortsRefreshShowcaseSeenKey, true);
  }

  String getLanguage() {
    return _settingsBox.get(AppConstants.languageKey, defaultValue: 'en');
  }

  Future<void> saveLanguage(String langCode) async {
    await _settingsBox.put(AppConstants.languageKey, langCode);
  }

  String getPreferredMediaLang() {
    return _settingsBox.get(
      AppConstants.preferredMediaLangKey,
      defaultValue: AppConstants.defaultMediaLang,
    );
  }

  Future<void> savePreferredMediaLang(String lang) async {
    await _settingsBox.put(AppConstants.preferredMediaLangKey, lang);
  }

  /// The catalogue kind currently being browsed.
  ///
  /// Persisted, because somebody who came to read manga is still reading manga
  /// tomorrow — resetting to video on every launch would make the mode a thing
  /// you set rather than a thing you are in.
  /// The home bands, repaired on the way out — see [sanitizeRailOrder].
  List<String> getHomeRailOrder() {
    final raw = _settingsBox.get(
      ProfileScope.key(AppConstants.homeRailOrderKey),
    );
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).toList();
  }

  /// The bands switched off.
  ///
  /// With nothing stored this is not empty: the opt-in bands start off. A band
  /// added in a new version arrives in everybody's rail order, and an empty
  /// hidden set would mean every existing install found something new on Home
  /// that nobody asked for.
  Set<String> getHomeRailHidden() {
    final raw = _settingsBox.get(
      ProfileScope.key(AppConstants.homeRailHiddenKey),
    );
    if (raw is! List) return HomeRail.optIn;
    final stored = raw.map((e) => e.toString()).toSet();
    // An opt-in band that predates this install's stored set has never been
    // answered, so it is still off. Once the question is answered the band's
    // id is written either way, which is what takes it out of this branch.
    final answered = getAnsweredHomeSuggestions();
    return {
      ...stored,
      for (final id in HomeRail.optIn)
        if (!answered.contains(id)) id,
    };
  }

  /// Home suggestions that have been put to the viewer and answered.
  Set<String> getAnsweredHomeSuggestions() {
    final raw = _settingsBox.get(
      ProfileScope.key(AppConstants.homeSuggestionsAnsweredKey),
    );
    if (raw is! List) return const {};
    return raw.map((e) => e.toString()).toSet();
  }

  bool hasAnsweredHomeSuggestion(String id) =>
      getAnsweredHomeSuggestions().contains(id);

  /// Records the answer and applies it, in one write.
  ///
  /// All of it together, because it is one decision: a yes that recorded the
  /// answer without switching the band on would ask once and do nothing.
  ///
  /// [after] is the band the offer was shown under, and a yes moves the new
  /// band to sit directly beneath it — somebody who accepts a card between
  /// Genres and Live TV should get the band there, not wherever the default
  /// order happens to put it.
  Future<void> answerHomeSuggestion(
    String id, {
    required bool accepted,
    String? after,
  }) async {
    final answered = {...getAnsweredHomeSuggestions(), id};
    await _settingsBox.put(
      ProfileScope.key(AppConstants.homeSuggestionsAnsweredKey),
      answered.toList(),
    );
    final hidden = getHomeRailHidden();
    // Sanitized first: nothing may be stored yet, and an order that does not
    // contain the band cannot have it moved within it.
    var order = [for (final r in sanitizeRailOrder(getHomeRailOrder())) r.id];
    if (accepted && after != null) {
      order = placeRailAfter(order, id, after);
    }
    await saveHomeRails(order, {
      for (final h in hidden)
        if (!(accepted && h == id)) h,
      if (!accepted) id,
    });
  }

  /// Switches a band off from the band itself, rather than from the customizer.
  Future<void> hideHomeRail(String id) async {
    await saveHomeRails(getHomeRailOrder(), {...getHomeRailHidden(), id});
  }

  Future<void> saveHomeRails(
    List<String> order,
    Set<String> hidden, {
    bool fromCustomizer = false,
  }) async {
    // Saving the editor is an explicit choice for every optional rail. Without
    // acknowledging it, getHomeRailHidden would hide a newly enabled rail again.
    if (fromCustomizer) {
      await _settingsBox.put(
        ProfileScope.key(AppConstants.homeSuggestionsAnsweredKey),
        {...getAnsweredHomeSuggestions(), ...HomeRail.optIn}.toList(),
      );
    }
    await _settingsBox.put(
      ProfileScope.key(AppConstants.homeRailOrderKey),
      order,
    );
    await _settingsBox.put(
      ProfileScope.key(AppConstants.homeRailHiddenKey),
      hidden.toList(),
    );
    homeRailsChanged.value = !homeRailsChanged.value;
  }

  /// Notified when the bands change, so Home rebuilds the moment the sheet is
  /// saved rather than on its next visit.
  final ValueNotifier<bool> homeRailsChanged = ValueNotifier<bool>(false);

  /// Whether downloads wait for Wi-Fi.
  bool get downloadWifiOnly =>
      _settingsBox.get(AppConstants.downloadWifiOnlyKey, defaultValue: false) ==
      true;

  /// How long the queue waits after one download before starting the next.
  ///
  /// Zero is the old behaviour and the default. It exists because some hosts
  /// count requests rather than bytes and hand out a temporary block to a
  /// client that starts six files back to back — a gap turns a ban into a
  /// slower queue.
  int get downloadCooldownSeconds {
    // Its row is not in the store build, so a saved pause could not be undone.
    if (edition.store) return 0;
    final raw = _settingsBox.get(
      AppConstants.downloadCooldownKey,
      defaultValue: 0,
    );
    final value = raw is int ? raw : int.tryParse('$raw') ?? 0;
    return value.clamp(0, 600);
  }

  Future<void> setDownloadCooldownSeconds(int value) async {
    await _settingsBox.put(
      AppConstants.downloadCooldownKey,
      value.clamp(0, 600),
    );
  }

  /// How dates are written across the app.
  ///
  /// Stored as the pattern itself rather than as an enum index, so a locale
  /// that wants something this app has not thought of is one string away and
  /// an old stored value keeps meaning what it meant.
  String get dateFormatPattern =>
      _settingsBox.get(AppConstants.dateFormatKey, defaultValue: '') as String;

  Future<void> setDateFormatPattern(String pattern) async {
    await _settingsBox.put(AppConstants.dateFormatKey, pattern);
  }

  Future<void> setDownloadWifiOnly(bool value) async {
    await _settingsBox.put(AppConstants.downloadWifiOnlyKey, value);
    downloadWifiOnlyChanged.value = value;
  }

  /// Notified when the setting changes, so a queue that is holding can start
  /// the moment it is switched off rather than at the next app launch.
  final ValueNotifier<bool> downloadWifiOnlyChanged = ValueNotifier<bool>(
    false,
  );

  /// The volume downloads are kept on, or empty for the app's own directory.
  String getDownloadLocation() =>
      _settingsBox.get(AppConstants.downloadLocationKey, defaultValue: '')
          as String;

  Future<void> setDownloadLocation(String path) =>
      _settingsBox.put(AppConstants.downloadLocationKey, path.trim());

  String getContentMode() =>
      _settingsBox.get(AppConstants.contentModeKey, defaultValue: 'video')
          as String;

  Future<void> setContentMode(String id) async {
    await _settingsBox.put(AppConstants.contentModeKey, id);
    contentModeChanged.value = !contentModeChanged.value;
  }

  /// Notified when the mode changes, so every surface showing a source list
  /// narrows at the same moment rather than on its next rebuild.
  final ValueNotifier<bool> contentModeChanged = ValueNotifier<bool>(false);

  String getPlayerEngine() {
    return _settingsBox.get(
      AppConstants.playerEngineKey,
      defaultValue: AppConstants.defaultPlayerEngine,
    );
  }

  Future<void> savePlayerEngine(String engineId) async {
    await _settingsBox.put(AppConstants.playerEngineKey, engineId);
  }

  /// The picture profile every video starts on.
  ///
  /// A setting rather than a per-episode choice: the reason to darken the
  /// picture is the room, not the title, and re-picking it every episode is how
  /// a feature becomes one nobody uses.
  String getColorProfile() =>
      _settingsBox.get(AppConstants.colorProfileKey, defaultValue: 'natural')
          as String;

  Future<void> setColorProfile(String id) async {
    await _settingsBox.put(AppConstants.colorProfileKey, id);
  }

  /// The Anime4K preset, off by default.
  ///
  /// Off rather than "sharpen on a good phone": the chain is a download and a
  /// real GPU cost, and turning it on for somebody who never asked is how a
  /// player starts dropping frames on a device that was fine yesterday.
  String getShaderPreset() =>
      _settingsBox.get(AppConstants.shaderPresetKey, defaultValue: 'off')
          as String;

  Future<void> setShaderPreset(String id) async {
    await _settingsBox.put(AppConstants.shaderPresetKey, id);
  }

  String getShaderTier() =>
      _settingsBox.get(AppConstants.shaderTierKey, defaultValue: 'mid')
          as String;

  Future<void> setShaderTier(String id) async {
    await _settingsBox.put(AppConstants.shaderTierKey, id);
  }

  bool get askEngineOnPlay {
    return _settingsBox.get(
          AppConstants.askEngineOnPlayKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> setAskEngineOnPlay(bool value) async {
    await _settingsBox.put(AppConstants.askEngineOnPlayKey, value);
  }

  // --- Playback defaults -----------------------------------------------
  //
  // Every default below seeds a control that already existed inside the
  // player. Reads are clamped to the same ranges the in-player controls
  // enforce, so a hand-edited or corrupted box can never push the player into
  // a state its own UI could not produce.

  double getDefaultPlaybackSpeed() {
    final raw = _settingsBox.get(
      AppConstants.defaultPlaybackSpeedKey,
      defaultValue: 1.0,
    );
    final v = raw is num ? raw.toDouble() : 1.0;
    return v.clamp(0.25, 4.0);
  }

  Future<void> saveDefaultPlaybackSpeed(double speed) async {
    await _settingsBox.put(AppConstants.defaultPlaybackSpeedKey, speed);
  }

  /// Stored as the enum's stable name (`contain` / `cover` / `fill`), never its
  /// index — reordering the enum must not silently repoint existing installs.
  String getDefaultPlayerFit() {
    return _settingsBox.get(
      AppConstants.defaultPlayerFitKey,
      defaultValue: 'contain',
    );
  }

  Future<void> saveDefaultPlayerFit(String fit) async {
    await _settingsBox.put(AppConstants.defaultPlayerFitKey, fit);
  }

  /// How the player's controls are drawn on an iPhone; stored by name.
  PlayerControlsStyle get playerControlsStyle =>
      storedPlayerControlsStyle ?? PlayerControlsStyle.fallback;

  /// The style the viewer chose, or null when they never have.
  PlayerControlsStyle? get storedPlayerControlsStyle {
    final raw = _settingsBox.get(AppConstants.playerControlsStyleKey);
    if (raw == null) return null;
    final style = PlayerControlsStyle.fromName(raw);
    // An offer the app no longer makes wrote "classic" for anything but a yes,
    // a tap beside its card included. That was not a choice.
    if (style == PlayerControlsStyle.classicGlass &&
        _settingsBox.get(AppConstants.nativeControlsOfferedKey) == true) {
      return null;
    }
    return style;
  }

  Future<void> setPlayerControlsStyle(PlayerControlsStyle style) async {
    await _settingsBox.delete(AppConstants.nativeControlsOfferedKey);
    await _settingsBox.put(AppConstants.playerControlsStyleKey, style.name);
  }

  /// A [QualityPreference] value; anything unknown reads as Auto.
  int get preferredQuality => QualityPreference.normalize(
    _settingsBox.get(AppConstants.preferredQualityKey),
  );

  Future<void> savePreferredQuality(int value) async {
    await _settingsBox.put(AppConstants.preferredQualityKey, value);
  }

  /// Defaults to true — auto-advance is what the player has always done, and
  /// this key exists only so it can be turned *off*.
  bool get autoPlayNextEpisode {
    return _settingsBox.get(
          AppConstants.autoPlayNextEpisodeKey,
          defaultValue: true,
        ) ==
        true;
  }

  Future<void> setAutoPlayNextEpisode(bool value) async {
    await _settingsBox.put(AppConstants.autoPlayNextEpisodeKey, value);
  }

  /// Whether the player opens paused rather than playing.
  ///
  /// Off by default, because tapping a title is asking to watch it. It is on
  /// for two real cases: metered data, where half a minute of an autoplaying
  /// stream is a cost somebody did not agree to, and picking an episode to
  /// read the description or set a subtitle track before it starts.
  bool get startPaused =>
      _settingsBox.get(AppConstants.startPausedKey, defaultValue: false) ==
      true;

  Future<void> setStartPaused(bool value) async {
    await _settingsBox.put(AppConstants.startPausedKey, value);
  }

  /// Watch without recording what was watched.
  ///
  /// Persisted rather than session-scoped, and deliberately so: the failure a
  /// viewer cares about is the one where it was off when they thought it was
  /// on. Surviving a restart errs toward privacy; the player and the settings
  /// row both show it is active so it cannot be left on unnoticed.
  bool get isIncognito {
    return _settingsBox.get(
          ProfileScope.key(AppConstants.incognitoKey),
          defaultValue: false,
        ) ==
        true;
  }

  /// Notified when [isIncognito] changes.
  ///
  /// A mode that suppresses history has to be visible wherever the viewer
  /// actually is, and that is the home screen — not a sheet inside the player,
  /// which nobody opens to check whether they are being recorded. Anything
  /// showing the state listens here rather than polling.
  final ValueNotifier<bool> incognitoChanged = ValueNotifier<bool>(false);

  Future<void> setIncognito(bool value) async {
    await _settingsBox.put(ProfileScope.key(AppConstants.incognitoKey), value);
    incognitoChanged.value = value;
  }

  /// Skip openings and endings automatically instead of offering a button.
  ///
  /// Defaults to off. Skip times are crowd-sourced, and a wrong one that jumps
  /// the viewer ninety seconds into the episode is a far worse first impression
  /// than a button they chose not to press.
  bool get autoSkipIntro {
    return _settingsBox.get(
          AppConstants.autoSkipIntroKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> setAutoSkipIntro(bool value) async {
    await _settingsBox.put(AppConstants.autoSkipIntroKey, value);
  }

  /// The `category` the backend gave a provider ('anime', 'movies', …).
  ///
  /// Read from the cached provider list rather than fetched: callers are on hot
  /// paths (the player asks once per episode) and an empty answer is harmless —
  /// it only ever gates an optional extra.
  String providerCategory(String providerId) {
    if (providerId.isEmpty) return '';
    for (final p in getCachedProviders()) {
      if (p['id'] == providerId) return '${p['category'] ?? ''}';
    }
    return '';
  }

  int getDoubleTapSeekSeconds() {
    final raw = _settingsBox.get(
      AppConstants.doubleTapSeekSecondsKey,
      defaultValue: 10,
    );
    final v = raw is num ? raw.toInt() : 10;
    return v.clamp(5, 60);
  }

  Future<void> saveDoubleTapSeekSeconds(int seconds) async {
    await _settingsBox.put(AppConstants.doubleTapSeekSecondsKey, seconds);
  }

  double getLongPressBoost() {
    final raw = _settingsBox.get(
      AppConstants.longPressBoostKey,
      defaultValue: 2.0,
    );
    final v = raw is num ? raw.toDouble() : 2.0;
    return v.clamp(1.25, 4.0);
  }

  Future<void> saveLongPressBoost(double rate) async {
    await _settingsBox.put(AppConstants.longPressBoostKey, rate);
  }

  /// The desktop player's own volume (1.0 = 100%, up to 1.5 on mpv) and mute.
  ({Object? level, Object? muted}) getDesktopVolume() => (
    level: _settingsBox.get(AppConstants.desktopVolumeKey),
    muted: _settingsBox.get(AppConstants.desktopMutedKey),
  );

  Future<void> saveDesktopVolume(double level, bool muted) async {
    await _settingsBox.put(AppConstants.desktopVolumeKey, level);
    await _settingsBox.put(AppConstants.desktopMutedKey, muted);
  }

  /// The language of the last subtitle and sound track picked on this
  /// computer ("off" for no subtitles), for a title with no choice of its own.
  ({String? subtitle, String? audio}) getDesktopTracks() {
    String? text(String key) {
      final v = _settingsBox.get(key);
      return v is String && v.isNotEmpty ? v : null;
    }

    return (
      subtitle: text(AppConstants.desktopSubtitleKey),
      audio: text(AppConstants.desktopAudioKey),
    );
  }

  Future<void> saveDesktopSubtitle(String choice) =>
      _settingsBox.put(AppConstants.desktopSubtitleKey, choice);

  Future<void> saveDesktopAudio(String language) =>
      _settingsBox.put(AppConstants.desktopAudioKey, language);

  /// Whether to remind before an episode on the AniList list airs.
  bool get airingRemindersEnabled =>
      _settingsBox.get(AppConstants.airingRemindersKey, defaultValue: false) ==
      true;

  Future<void> setAiringRemindersEnabled(bool value) =>
      _settingsBox.put(AppConstants.airingRemindersKey, value);

  /// How many reminders were scheduled last time, so exactly those can be
  /// cancelled before the next batch.
  int get airingReminderCount {
    final raw = _settingsBox.get(
      AppConstants.airingReminderCountKey,
      defaultValue: 0,
    );
    return raw is int && raw >= 0 ? raw : 0;
  }

  Future<void> setAiringReminderCount(int value) => _settingsBox.put(
    AppConstants.airingReminderCountKey,
    value < 0 ? 0 : value,
  );

  /// Channels the user pinned to the top of Live TV.
  ///
  /// Ids rather than whole channels: the line-up comes from the server and a
  /// stored copy would go stale the first time a channel is renamed.
  List<String> getLiveTvFavourites() {
    final raw = _settingsBox.get(AppConstants.liveTvFavouritesKey);
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  Future<void> setLiveTvFavourites(List<String> ids) =>
      _settingsBox.put(AppConstants.liveTvFavouritesKey, ids);

  /// The last channels watched, most recent first.
  ///
  /// Live TV is flipped through rather than browsed — you come back to the same
  /// three or four channels — so where you were last is worth more here than a
  /// catalogue is.
  List<String> getLiveTvRecent() {
    final raw = _settingsBox.get(AppConstants.liveTvRecentKey);
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  /// Bounded: a history of everything ever watched is not a shortcut any more.
  ///
  /// Nothing in incognito. This is history by another name — it is drawn on
  /// the home screen as a row of channels you were just watching — and it was
  /// the only shelf in the app the mode did not cover.
  Future<void> pushLiveTvRecent(String id) async {
    if (isIncognito) return;
    final ids = [
      id,
      ...getLiveTvRecent().where((e) => e != id),
    ].take(12).toList();
    return _settingsBox.put(AppConstants.liveTvRecentKey, ids);
  }

  /// The Live TV folder or country that was open when the viewer left, as
  /// `folder:<name>`, `country:<code>` or `all`; null for the top level.
  ///
  /// Live TV is opened for the same folder over and over — somebody who
  /// watches Indian channels opens India every time — so the screen reopens
  /// where it was left instead of making them find it again.
  String? getLiveTvScope() {
    final raw = _settingsBox.get(AppConstants.liveTvScopeKey);
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  Future<void> setLiveTvScope(String? scope) async {
    if (scope == null) {
      await _settingsBox.delete(AppConstants.liveTvScopeKey);
      return;
    }
    await _settingsBox.put(AppConstants.liveTvScopeKey, scope);
    if (isIncognito) return;
    final history = [
      scope,
      ...getLiveTvScopeHistory().where((e) => e != scope),
    ].take(8).toList();
    await _settingsBox.put(AppConstants.liveTvScopeHistoryKey, history);
  }

  /// Folders and countries opened lately, most recent first — the row of
  /// shortcuts at the top of Live TV. Not kept in incognito, like the
  /// channel history beside it.
  List<String> getLiveTvScopeHistory() {
    final raw = _settingsBox.get(AppConstants.liveTvScopeHistoryKey);
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  /// Enough of a channel to draw it without having fetched the page it is on.
  ///
  /// Favourites and recents are ids, and once the line-up is paged there is no
  /// guarantee the page holding a given id was ever loaded — so a pinned
  /// channel would simply vanish from its own shelf. The card is written back
  /// whenever the channel is seen, so it stays close to current, and it is kept
  /// only for the handful of ids that need it.
  Map<String, Map<String, String>> getLiveTvCards() {
    final raw = _settingsBox.get(AppConstants.liveTvCardsKey);
    if (raw is! Map) return {};
    final out = <String, Map<String, String>>{};
    raw.forEach((key, value) {
      if (value is Map) {
        out[key.toString()] = {
          for (final e in value.entries)
            e.key.toString(): e.value?.toString() ?? '',
        };
      }
    });
    return out;
  }

  Future<void> setLiveTvCards(Map<String, Map<String, String>> cards) =>
      _settingsBox.put(AppConstants.liveTvCardsKey, cards);

  bool get brightnessGestureEnabled {
    return _settingsBox.get(
          AppConstants.brightnessGestureKey,
          defaultValue: true,
        ) ==
        true;
  }

  Future<void> setBrightnessGestureEnabled(bool value) async {
    await _settingsBox.put(AppConstants.brightnessGestureKey, value);
  }

  bool get heroTrailerAutoplay {
    if (edition.store) return false;
    return _settingsBox.get(
          AppConstants.heroTrailerAutoplayKey,
          defaultValue: true,
        ) ==
        true;
  }

  bool get discordPresenceEnabled {
    return _settingsBox.get(
          AppConstants.discordPresenceKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> setDiscordPresenceEnabled(bool value) async {
    await _settingsBox.put(AppConstants.discordPresenceKey, value);
  }

  Future<void> setHeroTrailerAutoplay(bool value) async {
    await _settingsBox.put(AppConstants.heroTrailerAutoplayKey, value);
    heroTrailerAutoplayChanged.value = value;
  }

  /// So an open detail page stops its preview the moment the setting is turned
  /// off, rather than on the next visit.
  final ValueNotifier<bool> heroTrailerAutoplayChanged = ValueNotifier<bool>(
    true,
  );

  bool get volumeGestureEnabled {
    return _settingsBox.get(
          AppConstants.volumeGestureKey,
          defaultValue: true,
        ) ==
        true;
  }

  Future<void> setVolumeGestureEnabled(bool value) async {
    await _settingsBox.put(AppConstants.volumeGestureKey, value);
  }

  /// Android: Home while a video plays shrinks it into picture-in-picture.
  bool get autoPipEnabled =>
      _settingsBox.get(AppConstants.autoPipKey, defaultValue: true) == true;

  Future<void> setAutoPipEnabled(bool value) =>
      _settingsBox.put(AppConstants.autoPipKey, value);

  /// Explicit on/off answers for the player info overlay, or null when the
  /// viewer has never opened the picker.
  ///
  /// Hive hands back `Map<dynamic, dynamic>`, so the cast is not optional —
  /// reading it as `Map<String, bool>` throws on the first launch after a
  /// write, which is the one path a debug run never takes.
  Map<String, bool>? getPlayerInfoFields() {
    final raw = _settingsBox.get(AppConstants.playerInfoFieldsKey);
    if (raw is! Map) return null;
    final out = <String, bool>{};
    raw.forEach((k, v) {
      if (k is String && v is bool) out[k] = v;
    });
    return out.isEmpty ? null : out;
  }

  Future<void> setPlayerInfoFields(Map<String, bool> value) =>
      _settingsBox.put(AppConstants.playerInfoFieldsKey, value);

  /// The stored bar arrangement, or an empty map when it has never been edited.
  Map<String, List<String>> getPlayerControlsLayout() {
    final raw = _settingsBox.get(AppConstants.playerControlsLayoutKey);
    if (raw is! Map) return const {};
    final out = <String, List<String>>{};
    raw.forEach((k, v) {
      if (k is! String || v is! List) return;
      out[k] = [
        for (final e in v)
          if (e is String) e,
      ];
    });
    return out;
  }

  Future<void> setPlayerControlsLayout(Map<String, List<String>> value) =>
      _settingsBox.put(AppConstants.playerControlsLayoutKey, value);

  Future<void> clearPlayerControlsLayout() =>
      _settingsBox.delete(AppConstants.playerControlsLayoutKey);

  bool get keepScreenOn {
    return _settingsBox.get(AppConstants.keepScreenOnKey, defaultValue: true) ==
        true;
  }

  Future<void> setKeepScreenOn(bool value) async {
    await _settingsBox.put(AppConstants.keepScreenOnKey, value);
  }

  /// In-memory mirror of [AppConstants.telegramPromoSeenKey].
  ///
  /// [setTelegramPromoSeen] is called fire-and-forget from the promo sheet, so
  /// between the call and the Hive flush a second synchronous read would still
  /// see `false` and let another sheet through. Writing the mirror before the
  /// `await` closes that window.
  bool? _telegramPromoSeen;

  bool get hasTelegramPromoSeen {
    return _telegramPromoSeen ??=
        _settingsBox.get(
          AppConstants.telegramPromoSeenKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> setTelegramPromoSeen(bool value) async {
    _telegramPromoSeen = value; // visible to the very next synchronous read
    await _settingsBox.put(AppConstants.telegramPromoSeenKey, value);
  }

  Future<void> markTelegramPromoSeen() => setTelegramPromoSeen(true);

  /// It used to open on every launch until its checkbox was ticked.
  static const Duration telegramPromoEvery = Duration(days: 30);

  bool get telegramPromoDue {
    if (hasTelegramPromoSeen) return false;
    final at = _settingsBox.get(AppConstants.telegramPromoShownAtKey);
    if (at is! int) return true;
    final since = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(at),
    );
    return since >= telegramPromoEvery;
  }

  Future<void> markTelegramPromoShown() => _settingsBox.put(
    AppConstants.telegramPromoShownAtKey,
    DateTime.now().millisecondsSinceEpoch,
  );

  bool get isAmoledMode {
    return _settingsBox.get(AppConstants.amoledModeKey, defaultValue: false) ==
        true;
  }

  Future<void> setAmoledMode(bool enabled) async {
    await _settingsBox.put(AppConstants.amoledModeKey, enabled);
  }

  bool get isWinterMode =>
      _settingsBox.get(AppConstants.winterModeKey, defaultValue: false) == true;

  Future<void> setWinterMode(bool enabled) =>
      _settingsBox.put(AppConstants.winterModeKey, enabled);

  bool get isWinterSnow =>
      _settingsBox.get(AppConstants.winterSnowKey, defaultValue: true) != false;

  Future<void> setWinterSnow(bool enabled) =>
      _settingsBox.put(AppConstants.winterSnowKey, enabled);

  /// Accent colour id, or `AppAccent.customId`. Empty ⇒ never chosen, so the
  /// caller falls back to the shipped default rather than to a stored value.
  String get accentId {
    final raw = _settingsBox.get(AppConstants.accentIdKey);
    return raw is String ? raw : '';
  }

  Future<void> setAccentId(String id) async {
    await _settingsBox.put(AppConstants.accentIdKey, id);
  }

  /// The user's own accent as a 32-bit ARGB int, or null if they never picked
  /// one. Anything non-int in the box is treated as absent: a corrupt value
  /// must fall back to a preset, never crash the first paint.
  int? get customAccentArgb {
    final raw = _settingsBox.get(AppConstants.customAccentKey);
    return raw is int ? raw : null;
  }

  Future<void> setCustomAccentArgb(int argb) async {
    await _settingsBox.put(AppConstants.customAccentKey, argb);
  }

  /// The last Material You colour, or null if it was never read. See
  /// [AppConstants.systemAccentKey].
  int? get systemAccentArgb {
    final raw = _settingsBox.get(AppConstants.systemAccentKey);
    return raw is int ? raw : null;
  }

  Future<void> setSystemAccentArgb(int argb) async {
    await _settingsBox.put(AppConstants.systemAccentKey, argb);
  }

  bool get isNavTinted {
    return _settingsBox.get(AppConstants.tintNavKey, defaultValue: true) ==
        true;
  }

  Future<void> setNavTinted(bool enabled) async {
    await _settingsBox.put(AppConstants.tintNavKey, enabled);
  }

  bool get hasOnboardingSeen {
    return _settingsBox.get(
          AppConstants.onboardingSeenKey,
          defaultValue: false,
        ) ==
        true;
  }

  bool get hasAgreedToConduct =>
      _settingsBox.get(AppConstants.conductAgreedKey, defaultValue: false) ==
      true;

  Future<void> agreeToConduct() =>
      _settingsBox.put(AppConstants.conductAgreedKey, true);

  Future<void> markOnboardingSeen() async {
    await _settingsBox.put(AppConstants.onboardingSeenKey, true);
  }

  /// What the active profile said it likes. Empty until onboarding or
  /// Settings → Personalize asked.
  TasteProfile getTasteProfile() =>
      _readTaste(ProfileScope.key(AppConstants.tasteProfileKey));

  /// Another profile's, by its namespace (null for the default profile).
  TasteProfile getTasteProfileFor(String? namespace) =>
      _readTaste(ProfileScope.keyFor(AppConstants.tasteProfileKey, namespace));

  TasteProfile _readTaste(String key) {
    final raw = _settingsBox.get(key);
    if (raw is! String || raw.isEmpty) return TasteProfile.empty;
    try {
      return TasteProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return TasteProfile.empty;
    }
  }

  Future<void> saveTasteProfile(TasteProfile taste) =>
      _writeTaste(ProfileScope.key(AppConstants.tasteProfileKey), taste);

  Future<void> saveTasteProfileFor(String? namespace, TasteProfile taste) =>
      _writeTaste(
        ProfileScope.keyFor(AppConstants.tasteProfileKey, namespace),
        taste,
      );

  Future<void> _writeTaste(String key, TasteProfile taste) async {
    await _settingsBox.put(key, jsonEncode(taste.toJson()));
    tasteChanged.value++;
  }

  /// Bumped on every taste write, so Home's band picks the change up at once.
  final ValueNotifier<int> tasteChanged = ValueNotifier<int>(0);

  /// The setup in progress, or null. Device-level: the flow runs before any
  /// profile is known.
  Map<String, dynamic>? getOnboardingFlow() {
    final raw = _settingsBox.get(AppConstants.onboardingFlowKey);
    if (raw is! String || raw.isEmpty) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveOnboardingFlow(Map<String, dynamic>? flow) async {
    if (flow == null) {
      await _settingsBox.delete(AppConstants.onboardingFlowKey);
    } else {
      await _settingsBox.put(AppConstants.onboardingFlowKey, jsonEncode(flow));
    }
  }

  bool get hasDeeplinkPromptSeen {
    return _settingsBox.get(
          AppConstants.deeplinkPromptSeenKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> markDeeplinkPromptSeen() async {
    await _settingsBox.put(AppConstants.deeplinkPromptSeenKey, true);
  }

  bool get isDeeplinkOptIn {
    return _settingsBox.get(
          AppConstants.deeplinkOptInKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> setDeeplinkOptIn(bool value) async {
    await _settingsBox.put(AppConstants.deeplinkOptInKey, value);
  }

  bool get isAppLockEnabled {
    return _settingsBox.get(
          AppConstants.appLockEnabledKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    await _settingsBox.put(AppConstants.appLockEnabledKey, enabled);
  }

  int get appLockPinLength {
    final v = _settingsBox.get(
      AppConstants.appLockPinLengthKey,
      defaultValue: 4,
    );
    return (v is int && (v == 4 || v == 6)) ? v : 4;
  }

  Future<void> setAppLockPinLength(int length) async {
    await _settingsBox.put(AppConstants.appLockPinLengthKey, length);
  }

  bool get isAppLockBiometricEnabled {
    return _settingsBox.get(
          AppConstants.appLockBiometricKey,
          defaultValue: false,
        ) ==
        true;
  }

  Future<void> setAppLockBiometricEnabled(bool enabled) async {
    await _settingsBox.put(AppConstants.appLockBiometricKey, enabled);
  }

  bool get useNativeTitleBar =>
      _settingsBox.get('use_native_title_bar', defaultValue: false) == true;

  Future<void> setUseNativeTitleBar(bool value) =>
      _settingsBox.put('use_native_title_bar', value);

  // Mobile bottom-nav style: 'solid' | 'glass' | 'classic' (default 'solid').
  bool get compactNavOnScroll =>
      _settingsBox.get('compact_nav_on_scroll', defaultValue: true) == true;
  Future<void> setCompactNavOnScroll(bool value) =>
      _settingsBox.put('compact_nav_on_scroll', value);

  String get navStyle {
    final v = _settingsBox.get('nav_style', defaultValue: 'solid');
    return v is String ? v : 'solid';
  }

  Future<void> setNavStyle(String value) =>
      _settingsBox.put('nav_style', value);

  /// 'side' unless 'floating' was chosen on this computer.
  String get desktopNavStyle =>
      _settingsBox.get('desktop_nav_style') == 'floating' ? 'floating' : 'side';

  Future<void> setDesktopNavStyle(String value) =>
      _settingsBox.put('desktop_nav_style', value);

  // Bottom-nav tab set + order (list of TabId.name). Absent ⇒ current shipped
  // 5 tabs ⇒ existing users see an identical bar (back-compat).
  List<String> get tabOrder {
    final v = _settingsBox.get('tab_order');
    if (v is List) return v.map((e) => e.toString()).toList();
    return [
      for (final id in const ['home', 'search', 'shorts', 'myList', 'profile'])
        if (edition.allowsTab(id)) id,
    ];
  }

  Future<void> setTabOrder(List<String> ids) =>
      _settingsBox.put('tab_order', ids);

  bool get isPrivateAlwaysAsk =>
      _settingsBox.get('private_always_ask', defaultValue: false) == true;

  Future<void> setPrivateAlwaysAsk(bool value) async =>
      _settingsBox.put('private_always_ask', value);

  /// Whether adult titles and sources appear anywhere in the app.
  ///
  /// One switch for all of it. There used to be a manga-only one, while
  /// AniList and TMDB were filtered unconditionally and CloudStream and
  /// Aniyomi not at all — so what "18+" meant depended on which screen asked.
  /// Everything reads this now: the source lists and pickers, the catalogue
  /// requests (sent to the backend as a header), AniList, torrent search.
  ///
  /// Off unless chosen. An install that had set the old manga-only switch
  /// explicitly keeps that choice; one that never touched it starts off —
  /// the old switch defaulted on, and a default is not a choice.
  bool get showAdultContent {
    if (edition.store || ProfileScope.isKids) return false;
    final chosen = _settingsBox.get(
      ProfileScope.key(AppConstants.adultContentKey),
    );
    if (chosen is bool) return chosen;
    if (ProfileScope.namespace != null) return false;
    final legacy = _settingsBox.get(AppConstants.showNsfwMangaSourcesKey);
    return legacy is bool && legacy;
  }

  Future<void> setShowAdultContent(bool enabled) async {
    if (ProfileScope.isKids) return;
    await _settingsBox.put(
      ProfileScope.key(AppConstants.adultContentKey),
      enabled,
    );
    adultContentChanged.value = !adultContentChanged.value;
  }

  /// Notified when [showAdultContent] changes, so every list built from it
  /// narrows or widens at the same moment.
  final ValueNotifier<bool> adultContentChanged = ValueNotifier<bool>(false);

  bool get readerSpread =>
      _settingsBox.get(AppConstants.readerSpreadKey, defaultValue: false) ==
      true;

  Future<void> setReaderSpread(bool value) async =>
      _settingsBox.put(AppConstants.readerSpreadKey, value);

  String getReaderMode(String contentUrl) {
    return _settingsBox.get(
      'reader_mode::$contentUrl',
      defaultValue: 'vertical',
    );
  }

  Future<void> saveReaderMode(String contentUrl, String mode) async {
    await _settingsBox.put('reader_mode::$contentUrl', mode);
  }

  bool getReaderRtl(String contentUrl) {
    return _settingsBox.get('reader_rtl::$contentUrl', defaultValue: false) ==
        true;
  }

  Future<void> saveReaderRtl(String contentUrl, bool rtl) async {
    await _settingsBox.put('reader_rtl::$contentUrl', rtl);
  }

  String getReaderBackground() {
    return _settingsBox.get('reader_bg', defaultValue: 'black');
  }

  Future<void> saveReaderBackground(String bg) async {
    await _settingsBox.put('reader_bg', bg);
  }

  // ── Novel typography ──────────────────────────────────────────────────────
  //
  // A novel chapter is a wall of text and the reader had exactly one control
  // over it: the background colour. Size, leading and justification were
  // constants in the widget, which is the difference between a chapter
  // somebody reads and one they give up on. Global rather than per-title:
  // these are how a person reads, not how one book is laid out.

  double getNovelFontSize() =>
      (_settingsBox.get('novel_font_size', defaultValue: 17.0) as num)
          .toDouble();

  Future<void> saveNovelFontSize(double v) async =>
      _settingsBox.put('novel_font_size', v);

  double getNovelLineHeight() =>
      (_settingsBox.get('novel_line_height', defaultValue: 1.62) as num)
          .toDouble();

  Future<void> saveNovelLineHeight(double v) async =>
      _settingsBox.put('novel_line_height', v);

  /// Empty means the platform default, which is what most prose should use.
  String getNovelFontFamily() =>
      _settingsBox.get('novel_font_family', defaultValue: '') as String;

  Future<void> saveNovelFontFamily(String v) async =>
      _settingsBox.put('novel_font_family', v);

  bool getNovelJustify() =>
      _settingsBox.get('novel_justify', defaultValue: false) == true;

  Future<void> saveNovelJustify(bool v) async =>
      _settingsBox.put('novel_justify', v);

  /// 'scroll', or 'book' for pages that turn.
  String getNovelLayout() =>
      _settingsBox.get('novel_layout', defaultValue: 'scroll') as String;

  Future<void> saveNovelLayout(String v) async =>
      _settingsBox.put('novel_layout', v);

  /// Empty until chosen; the reader then follows its background setting.
  String getNovelTheme() =>
      _settingsBox.get('novel_theme', defaultValue: '') as String;

  Future<void> saveNovelTheme(String v) async =>
      _settingsBox.put('novel_theme', v);

  double getNovelMargin() =>
      (_settingsBox.get('novel_margin', defaultValue: 20.0) as num).toDouble();

  Future<void> saveNovelMargin(double v) async =>
      _settingsBox.put('novel_margin', v);

  // ── Novel read-aloud ──────────────────────────────────────────────────────
  //
  // Device-level, like the typography above: which voices exist is a fact
  // about this device's speech engine.

  double getTtsRate() =>
      (_settingsBox.get('tts_rate', defaultValue: 1.0) as num).toDouble();

  Future<void> saveTtsRate(double v) async => _settingsBox.put('tts_rate', v);

  double getTtsPitch() =>
      (_settingsBox.get('tts_pitch', defaultValue: 1.0) as num).toDouble();

  Future<void> saveTtsPitch(double v) async => _settingsBox.put('tts_pitch', v);

  bool getTtsAutoNext() =>
      _settingsBox.get('tts_auto_next', defaultValue: true) == true;

  Future<void> saveTtsAutoNext(bool v) async =>
      _settingsBox.put('tts_auto_next', v);

  /// The chosen voice per language, by the engine's voice name. Per language
  /// because a reader of both Russian and English novels wants a voice for
  /// each, and one choice would be wrong for the other every time.
  String? getTtsVoice(String lang) {
    final raw = _settingsBox.get('tts_voices');
    if (raw is! String || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      final name = map is Map ? map[lang] : null;
      return name is String && name.isNotEmpty ? name : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveTtsVoice(String lang, String? name) async {
    final raw = _settingsBox.get('tts_voices');
    var map = <String, dynamic>{};
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) map = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    if (name == null || name.isEmpty) {
      map.remove(lang);
    } else {
      map[lang] = name;
    }
    await _settingsBox.put('tts_voices', jsonEncode(map));
  }

  /// Whether to translate a subtitle on play when the source has none in the
  /// chosen language. Off by default — it spends a shared, capped budget.
  bool getSubtitleAutoTranslate() {
    return _settingsBox.get(
          AppConstants.subtitleAutoTranslateKey,
          defaultValue: false,
        ) ==
        true;
  }

  static const String _supportKey = 'support_device_key';

  /// The random key a guest's support tickets belong to (features/support).
  ///
  /// Made once per install from a secure random source and kept on the device;
  /// the server stores only its hash. It goes to the support endpoints and
  /// nowhere else — whoever holds it can read those tickets, which is exactly
  /// what lets a viewer without an account read the answer to their question.
  String get supportDeviceKey {
    final saved = _settingsBox.get(_supportKey);
    if (saved is String && saved.length >= 32) return saved;
    final random = Random.secure();
    final key = base64Url
        .encode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    _settingsBox.put(_supportKey, key);
    return key;
  }

  Future<void> setSubtitleAutoTranslate(bool value) async {
    await _settingsBox.put(AppConstants.subtitleAutoTranslateKey, value);
  }

  /// Target language for subtitle translation. Falls back to the app language,
  /// which is the one the person already reads the interface in — but only
  /// when the translators can actually produce it.
  ///
  /// The two lists are not the same list and were never going to be. The
  /// interface is translated by people, once; a subtitle is translated at
  /// playback by whichever of Azure, DeepL and Google the deployment holds a
  /// key for. Cantonese is the case that made the difference matter: it is a
  /// perfectly good interface language and none of the three takes `yue` as a
  /// target, so falling straight through would have posted a code the provider
  /// rejects and shown the viewer a translation that silently never arrived.
  String getSubtitleTranslateLang() {
    final saved = _settingsBox.get(AppConstants.subtitleTranslateLangKey);
    if (saved is String && saved.isNotEmpty) return saved;
    final ui = getLanguage();
    if (kSubtitleTranslateLanguages.any((l) => l.$1 == ui)) return ui;
    return _kNearestTranslateTarget[ui] ?? 'en';
  }

  /// What to translate into for an interface language the translators do not
  /// offer. Readable rather than right: a Cantonese reader reads Chinese
  /// subtitles, which is a great deal better than none.
  static const Map<String, String> _kNearestTranslateTarget = {'yue': 'zh'};

  Future<void> setSubtitleTranslateLang(String lang) async {
    await _settingsBox.put(AppConstants.subtitleTranslateLangKey, lang.trim());
  }

  /// Target language for manga page translation. Follows the subtitle one
  /// until chosen.
  String getMangaTranslateLang() {
    final saved = _settingsBox.get(AppConstants.mangaTranslateLangKey);
    if (saved is String && saved.isNotEmpty) return saved;
    return getSubtitleTranslateLang();
  }

  Future<void> setMangaTranslateLang(String lang) async {
    await _settingsBox.put(AppConstants.mangaTranslateLangKey, lang.trim());
  }

  /// Translate each manga page as it comes on screen. Off by default: every
  /// new page spends one of the day's translations.
  bool get mangaAutoTranslate =>
      _settingsBox.get(
        AppConstants.mangaAutoTranslateKey,
        defaultValue: false,
      ) ==
      true;

  Future<void> setMangaAutoTranslate(bool value) async {
    await _settingsBox.put(AppConstants.mangaAutoTranslateKey, value);
  }

  SubtitleStyle getSubtitleStyle() {
    final raw = _settingsBox.get(AppConstants.subtitleStyleKey);
    if (raw is String && raw.isNotEmpty) {
      return SubtitleStyle.fromJsonString(raw);
    }
    return SubtitleStyle.defaults();
  }

  Future<void> saveSubtitleStyle(SubtitleStyle style) async {
    await _settingsBox.put(AppConstants.subtitleStyleKey, style.toJsonString());
  }

  /// Subtitle sync is tuned per title+episode: a shift that fixes episode 1 is
  /// usually wrong for episode 2, and it used to live in a bare ValueNotifier
  /// that reset to zero every time the player opened.
  int getSubtitleOffsetMs(String key) {
    final raw = _settingsBox.get('sub_offset::$key');
    return raw is int ? raw : 0;
  }

  Future<void> saveSubtitleOffsetMs(String key, int ms) async {
    if (ms == 0) {
      await _settingsBox.delete('sub_offset::$key');
      return;
    }
    await _settingsBox.put('sub_offset::$key', ms);
  }

  /// Frame-rate conversion factor for the active subtitle (1.0 = off).
  double getSubtitleRate(String key) {
    final raw = _settingsBox.get('sub_rate::$key');
    if (raw is num && raw > 0) return raw.toDouble();
    return 1.0;
  }

  Future<void> saveSubtitleRate(String key, double rate) async {
    if ((rate - 1.0).abs() < 0.00001) {
      await _settingsBox.delete('sub_rate::$key');
      return;
    }
    await _settingsBox.put('sub_rate::$key', rate);
  }

  /// Whether the first download has offered notification permission.
  bool get downloadPrimingShown =>
      _settingsBox.get('download_priming_shown', defaultValue: false) == true;

  Future<void> markDownloadPrimingShown() =>
      _settingsBox.put('download_priming_shown', true);
}
