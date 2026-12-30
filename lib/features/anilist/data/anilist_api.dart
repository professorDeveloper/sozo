import 'package:dio/dio.dart';
import 'package:soplay/features/anilist/data/anilist_constants.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';

/// Thin GraphQL transport for AniList.
///
/// Deliberately on its OWN Dio, not the app's: the app's client carries a Sozo
/// bearer token and a stack of interceptors (auth refresh, Cloudflare bypass)
/// that have no business firing at anilist.co — and sending our token to a third
/// party would be worse than pointless.
class AnilistApi {
  AnilistApi({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
            ),
          );

  final Dio _dio;

  /// Whether adult titles may be returned — the app's 18+ setting.
  ///
  /// A hook rather than a constructor argument: this class is built in several
  /// places that know nothing of settings, and every one of them must follow
  /// the same switch. Wired to the setting at startup; until then, and in
  /// tests, nothing adult comes back.
  static bool Function() allowAdult = () => false;

  /// When the next request may be sent, after AniList answered 429.
  ///
  /// AniList's budget is small and enforced hard, and the calendar spends
  /// several requests per day tapped — flicking across the strip trips it.
  /// Failing fast until the window reopens beats firing a request that is
  /// certain to be rejected.
  DateTime? _throttledUntil;

  static const String _rateLimitMessage = 'AniList is rate limiting requests';

  /// AniList refusing everything, and the reason it gave.
  ///
  /// Separate from [_throttledUntil]: a rate limit is our fault and clears in
  /// seconds, an outage is theirs and lasts as long as it lasts. Keeping them
  /// apart means we replay AniList's own words instead of telling the user to
  /// slow down when slowing down cannot help.
  DateTime? _outageUntil;
  String? _outageMessage;
  static const Duration _outageBackoff = Duration(minutes: 5);

  static Duration _retryAfter(Response<dynamic>? response) {
    final headers = response?.headers;
    final retryAfter = int.tryParse(headers?.value('retry-after') ?? '');
    if (retryAfter != null && retryAfter > 0) {
      return Duration(seconds: retryAfter.clamp(1, 300));
    }
    final reset = int.tryParse(headers?.value('x-ratelimit-reset') ?? '');
    if (reset != null) {
      final left = reset - DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (left > 0) return Duration(seconds: left.clamp(1, 300));
    }
    return const Duration(seconds: 60);
  }

  /// The media selection every query shares.
  ///
  /// One constant rather than a copy per query: the entity parses these fields
  /// unconditionally, so a field added to search but forgotten in the library
  /// query shows up as a silently missing value rather than an error.
  static const String _mediaFields = '''
    id
    idMal
    type
    episodes
    chapters
    volumes
    averageScore
    seasonYear
    format
    status
    siteUrl
    title { romaji english native }
    coverImage { large }
    bannerImage
    description(asHtml: false)
    isAdult
    nextAiringEpisode { episode airingAt }
  ''';

  /// The lean selection the airing calendar uses.
  ///
  /// A global day runs to a hundred-odd airings over several pages, and the
  /// heavy fields above — description most of all — cost a few hundred KB per
  /// day tapped for values the calendar never renders. Named next to
  /// [_mediaFields] rather than inlined so both selections stay visible
  /// together when a field is added.
  static const String _airingMediaFields = '''
    id
    episodes
    format
    status
    siteUrl
    title { romaji english native }
    coverImage { large }
    isAdult
  ''';

  /// Runs [query]. [token] is optional: search and media lookups are public,
  /// only the viewer's own list and any write need it.
  Future<Map<String, dynamic>> _run(
    String query, {
    Map<String, dynamic> variables = const {},
    String? token,
  }) async {
    final until = _throttledUntil;
    final now = DateTime.now();
    if (until != null && now.isBefore(until)) {
      throw AnilistException(
        _rateLimitMessage,
        rateLimited: true,
        retryAfter: until.difference(now),
      );
    }
    // While AniList is refusing everything there is nothing to gain by asking
    // again — and the calendar alone fires two requests per visit (the selected
    // day plus tomorrow's prefetch), every one of them a guaranteed failure.
    final outage = _outageUntil;
    if (outage != null && DateTime.now().isBefore(outage)) {
      throw AnilistException(
        _outageMessage ?? 'AniList is unavailable',
        outage: true,
      );
    }

    final Response<dynamic> response;
    try {
      response = await _dio.post(
        AnilistConstants.graphqlEndpoint,
        data: {'query': query, 'variables': variables},
        options: Options(
          headers: {if (token != null) 'Authorization': 'Bearer $token'},
        ),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 429) {
        final wait = _retryAfter(e.response);
        _throttledUntil = DateTime.now().add(wait);
        throw AnilistException(
          _rateLimitMessage,
          rateLimited: true,
          retryAfter: wait,
        );
      }
      // GraphQL errors normally arrive in a 200 body and are read below, but a
      // refusal comes back as a non-2xx — which Dio throws on, so the body was
      // discarded and the reason with it. When AniList disabled its API it
      // answered every query with 403 and "The AniList API has been temporarily
      // disabled due to severe stability issues", and every screen showed its
      // own generic "could not load" beside a Try again that could not work.
      final message = _graphqlError(e.response?.data);
      if (message != null) {
        // Back off only when the service is refusing everyone — 403, or a 5xx.
        // A 400 means we sent something wrong, and muting our own bug for five
        // minutes would hide it rather than fix it, so that one is reported and
        // the next call still goes out.
        final code = e.response?.statusCode ?? 0;
        final outage = code == 403 || code >= 500;
        if (outage) {
          _outageUntil = DateTime.now().add(_outageBackoff);
          _outageMessage = message;
        }
        throw AnilistException(message, outage: outage);
      }
      rethrow;
    }
    _throttledUntil = null;
    _outageUntil = null;
    _outageMessage = null;

    final body = response.data;
    if (body is! Map) throw const AnilistException('Unexpected AniList reply');

    // GraphQL reports failures in a 200 body, so a non-throwing Dio call is not
    // the same as a successful query.
    final message = _graphqlError(body);
    if (message != null) throw AnilistException(message);

    final data = body['data'];
    if (data is! Map) throw const AnilistException('AniList returned no data');
    return data.cast<String, dynamic>();
  }

  /// A staff credit reduced to its bare words, so one role is one string.
  ///
  /// AniList qualifies credits freely and by hand — "Story & Art (vols 1-41)",
  /// "Original Story (eps 1-12)", "Storyboard  (eps 16, 20)" with two spaces —
  /// so the same job arrives spelled a dozen ways. Dropping the parenthesis and
  /// everything that is not a letter leaves "story art", which a named set can
  /// be compared against exactly.
  static String _normalizeRole(String? raw) {
    if (raw == null) return '';
    return raw
        .replaceAll(RegExp(r'\([^)]*\)'), ' ')
        .toLowerCase()
        .replaceAll(RegExp('[^a-z]+'), ' ')
        .trim();
  }

  /// The credits that mean "this person wrote the thing", as [_normalizeRole]
  /// spells them. Everything absent from this set is somebody else's job on it:
  /// "story board", "storyboard", "story composition", "series composition",
  /// "story editor", "story supervisor", "original character design",
  /// "original work assistance".
  static const Set<String> _authorRoles = {
    'story',
    'story art',
    'original creator',
    'original story',
    'original work',
  };

  /// Drawn but not written. Only a last resort — see the author block.
  static const Set<String> _artistRoles = {'art'};

  /// The first message out of a GraphQL `errors` array, wherever it arrives —
  /// a 200 body or the body of a refusal. Null when the payload carries none.
  static String? _graphqlError(dynamic body) {
    if (body is! Map) return null;
    final errors = body['errors'];
    if (errors is! List || errors.isEmpty) return null;
    final first = errors.first;
    final message = first is Map ? first['message']?.toString() : null;
    return (message != null && message.isNotEmpty)
        ? message
        : 'AniList rejected the request';
  }

  /// Who the stored token belongs to. Also the cheapest way to tell whether a
  /// token is still valid — AniList tokens last about a year but can be revoked.
  Future<AnilistViewer> viewer(String token) async {
    const query = '''
      query {
        Viewer {
          id
          name
          avatar { large }
          siteUrl
        }
      }
    ''';
    final data = await _run(query, token: token);
    final v = data['Viewer'];
    if (v is! Map) throw const AnilistException('Not signed in to AniList');
    return AnilistViewer.fromJson(v.cast<String, dynamic>());
  }

  /// One of the viewer's lists, every status in one call.
  ///
  /// AniList returns it grouped by status; flattening here keeps the grouping
  /// decision in the UI rather than baking one layout into the transport.
  ///
  /// [type] is AniList's own split and defaults to ANIME, so the callers that
  /// only ever meant anime — the episode reminders among them — keep making
  /// exactly the request they made before. A reader asks for MANGA, which is
  /// also where their light novels are: AniList has no NOVEL type, only the
  /// format, so novels arrive in this same collection and are told apart after.
  Future<List<AnilistListEntry>> mediaList({
    required String token,
    required int userId,
    String type = 'ANIME',
  }) async {
    final query =
        '''
      query (\$userId: Int, \$type: MediaType) {
        MediaListCollection(userId: \$userId, type: \$type) {
          lists {
            entries {
              id
              status
              progress
              score(format: POINT_10)
              updatedAt
              media { $_mediaFields }
            }
          }
        }
      }
    ''';
    final data = await _run(
      query,
      variables: {'userId': userId, 'type': type},
      token: token,
    );

    final collection = data['MediaListCollection'];
    final lists = collection is Map ? collection['lists'] : null;
    if (lists is! List) return const [];

    // Custom lists make AniList repeat one entry under several list objects.
    // De-duped by entry id so a title on a custom list is not counted twice.
    final seen = <int>{};
    final out = <AnilistListEntry>[];
    for (final list in lists.whereType<Map>()) {
      final entries = list['entries'];
      if (entries is! List) continue;
      for (final raw in entries.whereType<Map>()) {
        final entry = AnilistListEntry.fromJson(raw.cast<String, dynamic>());
        if (seen.add(entry.id)) out.add(entry);
      }
    }
    return out;
  }

  /// A browse shelf: trending, popular, or a given season.
  ///
  /// Public, like search — discovery is the half of AniList that works without
  /// an account, and gating it behind one would hide the reason to make one.
  ///
  /// [season] and [seasonYear] travel together or not at all; AniList treats a
  /// season without its year as "this season of every year", which is not a
  /// shelf anybody wants.
  Future<List<AnilistMedia>> browse({
    String sort = 'TRENDING_DESC',
    String? season,
    int? seasonYear,
    String? status,
    int page = 1,
    int perPage = 30,
  }) async {
    final gql =
        '''
      query (\$sort: [MediaSort], \$season: MediaSeason, \$seasonYear: Int,
             \$status: MediaStatus, \$page: Int, \$perPage: Int) {
        Page(page: \$page, perPage: \$perPage) {
          media(
            # Fixed, unlike the list query's: this shelf's whole point is
            # `season` and `seasonYear`, and AniList only gives those to an
            # anime. A manga shelf would need a different sort and a different
            # row, so it is a screen of its own rather than a variable here.
            type: ANIME
            sort: \$sort
            season: \$season
            seasonYear: \$seasonYear
            status: \$status
            ${allowAdult() ? '' : 'isAdult: false'}
          ) {
            $_mediaFields
          }
        }
      }
    ''';

    final withSeason = season != null && seasonYear != null;
    final data = await _run(
      gql,
      variables: {
        'sort': [sort],
        'season': ?(withSeason ? season : null),
        'seasonYear': ?(withSeason ? seasonYear : null),
        'status': ?status,
        'page': page,
        'perPage': perPage,
      },
    );

    final pageData = data['Page'];
    final media = pageData is Map ? pageData['media'] : null;
    if (media is! List) return const [];
    return media
        .whereType<Map>()
        .map((e) => AnilistMedia.fromJson(e.cast<String, dynamic>()))
        .where((m) => allowAdult() || !m.isAdult)
        .toList(growable: false);
  }

  /// Public title search — used to attach an AniList id to something the user
  /// is watching from a source that knows nothing about AniList.
  ///
  /// [type] is AniList's own split and defaults to ANIME rather than to "both".
  /// Widening it silently would be the expensive mistake here: the skip-times
  /// lookup and the search suggestions both feed the id they find to services
  /// that only know anime, and a manga would arrive there as a plausible id
  /// for the wrong thing. A reader asks for MANGA — which is also AniList's
  /// type for a light novel.
  Future<List<AnilistMedia>> searchMedia(
    String query, {
    int perPage = 20,
    String type = 'ANIME',
  }) async {
    if (query.trim().isEmpty) return const [];
    final gql =
        '''
      query (\$search: String, \$type: MediaType, \$perPage: Int) {
        Page(page: 1, perPage: \$perPage) {
          media(search: \$search, type: \$type, sort: SEARCH_MATCH) {
            $_mediaFields
          }
        }
      }
    ''';
    final data = await _run(
      gql,
      variables: {'search': query.trim(), 'type': type, 'perPage': perPage},
    );
    final page = data['Page'];
    final media = page is Map ? page['media'] : null;
    if (media is! List) return const [];
    return media
        .whereType<Map>()
        .map((e) => AnilistMedia.fromJson(e.cast<String, dynamic>()))
        // Search feeds suggestions a person sees, as well as the matcher; an
        // adult title matched while the setting is off would be one they are
        // then shown.
        .where((m) => allowAdult() || !m.isAdult)
        .toList(growable: false);
  }

  /// The page for one title. See [AnilistMediaDetail] for what and why.
  ///
  /// [type] is AniList's own split, `ANIME` or `MANGA` (a light novel is
  /// MANGA with format NOVEL). Ids are unique across both, so it is a check
  /// rather than a lookup key: a manga id asked for as an anime is null, not
  /// the wrong record.
  Future<AnilistMediaDetail?> mediaDetail(int id, {String? type}) async {
    const gql =
        '''
      query (\$id: Int, \$type: MediaType) {
        Media(id: \$id, type: \$type) {
          $_mediaFields
          meanScore
          popularity
          duration
          countryOfOrigin
          source
          genres
          rankings { rank type context allTime year season }
          studios(isMain: true) { nodes { name } }
          staff(sort: RELEVANCE, perPage: 3) {
            edges { role node { name { full } } }
          }
          tags { name rank isMediaSpoiler }
          trailer { id site }
          characters(sort: [ROLE, RELEVANCE], perPage: 12) {
            edges {
              node { name { full } image { large } }
              voiceActors(language: JAPANESE, sort: RELEVANCE) {
                name { full }
                image { large }
              }
            }
          }
          recommendations(sort: RATING_DESC, perPage: 12) {
            nodes { mediaRecommendation { $_mediaFields } }
          }
        }
      }
    ''';
    final data = await _run(gql, variables: {'id': id, 'type': ?type});
    final raw = data['Media'];
    if (raw is! Map) return null;
    final m = raw.cast<String, dynamic>();

    // Who wrote it: a manga's answer to the studio line, and on an anime the
    // person whose book it came from.
    //
    // Only a writing credit counts, and the credit has to BE one rather than
    // contain one. AniList's role vocabulary is full of near misses that a
    // substring test cannot tell apart from the real thing: "Storyboard" and
    // "Story Supervisor" both hold "story", "Original Character Design" and
    // "Original Work Assistance" both hold "original", and every one of those
    // is a job done on somebody else's story. Relevance order makes this worse,
    // not better — AniList sorts the helper above the writer often enough that
    // whichever near miss matched first became the name printed under "Author".
    //
    // "Art" alone is the illustrator, so it is taken only when no writing
    // credit appears at all: on a manga drawn and written by one person AniList
    // sometimes files them that way, and there it is the right name — but it
    // must never outrank a real story credit sorted below it.
    String? author;
    String? artist;
    final staff = ((m['staff'] as Map?)?['edges'] as List?)?.whereType<Map>();
    for (final e in staff ?? const <Map>[]) {
      final name = ((e['node'] as Map?)?['name'] as Map?)?['full']?.toString();
      if (name == null || name.isEmpty) continue;
      final role = _normalizeRole(e['role']?.toString());
      if (_authorRoles.contains(role)) {
        author = name;
        break;
      }
      if (artist == null && _artistRoles.contains(role)) artist = name;
    }
    author ??= artist;

    // The ranking worth one line: this season's, if AniList has one, else
    // the all-time one. "#2 most popular this season" beats "#1043 all time".
    String? rankText;
    AnilistRank? rank;
    final rankings = (m['rankings'] as List?)?.whereType<Map>().toList() ?? [];
    Map? pick;
    for (final r in rankings) {
      if (r['allTime'] != true && r['season'] != null) {
        pick = r;
        break;
      }
    }
    pick ??= rankings.where((r) => r['allTime'] == true).firstOrNull;
    if (pick != null && pick['rank'] != null && pick['context'] != null) {
      rankText = '#${pick['rank']} ${pick['context']}';
      if (pick['rank'] case final num place) {
        rank = AnilistRank(
          rank: place.toInt(),
          popular: pick['type'] == 'POPULAR',
          season: pick['allTime'] == true ? null : pick['season']?.toString(),
          year: (pick['year'] as num?)?.toInt(),
        );
      }
    }

    final studios = (m['studios'] as Map?)?['nodes'] as List?;
    final studio = studios != null && studios.isNotEmpty
        ? (studios.first as Map)['name']?.toString()
        : null;

    final tags = <String>[
      for (final t in (m['tags'] as List?)?.whereType<Map>() ?? const <Map>[])
        if (t['isMediaSpoiler'] != true && (t['rank'] as num? ?? 0) >= 40)
          t['name'].toString(),
    ].take(8).toList();

    final characters = <AnilistCharacter>[
      for (final e
          in ((m['characters'] as Map?)?['edges'] as List?)?.whereType<Map>() ??
              const <Map>[])
        AnilistCharacter(
          name:
              ((e['node'] as Map?)?['name'] as Map?)?['full']?.toString() ?? '',
          image: ((e['node'] as Map?)?['image'] as Map?)?['large']?.toString(),
          voiceActor:
              (((e['voiceActors'] as List?)?.firstOrNull as Map?)?['name']
                      as Map?)?['full']
                  ?.toString(),
          voiceActorImage:
              (((e['voiceActors'] as List?)?.firstOrNull as Map?)?['image']
                      as Map?)?['large']
                  ?.toString(),
        ),
    ];

    final recs = <AnilistMedia>[
      for (final n
          in ((m['recommendations'] as Map?)?['nodes'] as List?)
                  ?.whereType<Map>() ??
              const <Map>[])
        if (n['mediaRecommendation'] is Map)
          AnilistMedia.fromJson(
            (n['mediaRecommendation'] as Map).cast<String, dynamic>(),
          ),
    ];

    final trailer = m['trailer'] as Map?;
    return AnilistMediaDetail(
      media: AnilistMedia.fromJson(m),
      meanScore: m['meanScore'] as int?,
      popularity: m['popularity'] as int?,
      rankText: rankText,
      rank: rank,
      studio: studio,
      author: author,
      source: m['source']?.toString(),
      durationMinutes: m['duration'] as int?,
      countryOfOrigin: m['countryOfOrigin']?.toString(),
      genres: [
        for (final g in (m['genres'] as List?) ?? const []) g.toString(),
      ],
      tags: tags,
      characters: characters,
      recommendations: recs,
      trailerYoutubeId: trailer != null && trailer['site'] == 'youtube'
          ? trailer['id']?.toString()
          : null,
    );
  }

  /// What AniList says is related to [mediaId], best-first.
  ///
  /// Its own small query rather than a field on the existing media fetch: this
  /// is asked once when somebody opens the Relations tab, and adding it to
  /// every detail load would pay for it on every title nobody looks at.
  ///
  /// Throws when AniList could not be asked: an empty list means the title has
  /// no relations.
  Future<List<AnilistRelation>> relations(int mediaId) async {
    if (mediaId <= 0) return const [];
    const gql = """
      query (\$id: Int) {
        Media(id: \$id) {
          relations {
            edges {
              relationType(version: 2)
              node {
                id
                type
                format
                status
                seasonYear
                title { romaji english }
                coverImage { large }
              }
            }
          }
        }
      }
    """;
    final data = await _run(gql, variables: {'id': mediaId});
    final media = data['Media'];
    final relations = media is Map ? media['relations'] : null;
    final edges = relations is Map ? relations['edges'] : null;
    if (edges is! List) return const [];
    final out = [
      for (final e in edges.whereType<Map>())
        AnilistRelation.fromEdge(e.cast<String, dynamic>()),
    ].where((r) => r.id > 0 && r.title.isNotEmpty).toList();
    out.sort((a, b) {
      final byRank = a.rank.compareTo(b.rank);
      if (byRank != 0) return byRank;
      // Within a relation type, oldest first — that is the order they were
      // made in, and for a sequence it is the order to watch them in.
      return (a.year ?? 0).compareTo(b.year ?? 0);
    });
    return out;
  }

  /// The MyAnimeList id for an AniList media, or null when there is none.
  ///
  /// Exists so a title the user linked BY HAND reaches MyAnimeList too. That
  /// link is the only thing that works for a translated or transliterated
  /// source title — no search will ever match one — so without this lookup MAL
  /// would silently track nothing for exactly the titles that needed the manual
  /// link in the first place.
  ///
  /// Deliberately its own tiny query rather than a field on [entryState]: it is
  /// asked once per title, cached by the caller, and needs no token.
  Future<int?> malIdFor(int mediaId) async {
    if (mediaId <= 0) return null;
    final gql = '''
      query (\$id: Int) {
        Media(id: \$id, type: ANIME) { idMal }
      }
    ''';
    final data = await _run(gql, variables: {'id': mediaId});
    final media = data['Media'];
    if (media is! Map) return null;
    final idMal = (media['idMal'] as num?)?.toInt();
    return (idMal != null && idMal > 0) ? idMal : null;
  }

  /// The AniList records for MyAnimeList ids, keyed by MAL id. Public, no
  /// token; asked fifty at a time, AniList's page cap.
  Future<Map<int, AnilistMedia>> mediaByMalIds(List<int> malIds) async {
    final ids = malIds.where((id) => id > 0).toSet().toList();
    final out = <int, AnilistMedia>{};
    const gql =
        '''
      query (\$ids: [Int], \$perPage: Int) {
        Page(page: 1, perPage: \$perPage) {
          media(idMal_in: \$ids, type: ANIME) {
            $_mediaFields
          }
        }
      }
    ''';
    for (var i = 0; i < ids.length; i += 50) {
      final chunk = ids.sublist(i, i + 50 > ids.length ? ids.length : i + 50);
      final data = await _run(gql, variables: {'ids': chunk, 'perPage': 50});
      final page = data['Page'];
      final media = page is Map ? page['media'] : null;
      if (media is! List) continue;
      for (final raw in media.whereType<Map>()) {
        final m = AnilistMedia.fromJson(raw.cast<String, dynamic>());
        final mal = m.idMal;
        if (mal != null && mal > 0) out[mal] = m;
      }
    }
    return out;
  }

  /// Everything airing between [from] and [to].
  ///
  /// Paged rather than a single large request: a day of global airings runs to
  /// a few dozen entries and AniList caps perPage at 50, so asking for one page
  /// silently truncates the evening. The cap on pages is a safety net against a
  /// window someone widens later, not a real limit — a day never reaches it.
  Future<List<AnilistScheduledAiring>> airingSchedule({
    required DateTime from,
    required DateTime to,
    bool? includeAdult,
  }) async {
    final adult = includeAdult ?? allowAdult();
    final gql =
        '''
      query (\$start: Int, \$end: Int, \$page: Int) {
        Page(page: \$page, perPage: 50) {
          pageInfo { hasNextPage }
          airingSchedules(
            airingAt_greater: \$start
            airingAt_lesser: \$end
            sort: TIME
          ) {
            episode
            airingAt
            media { $_airingMediaFields }
          }
        }
      }
    ''';

    // `airingAt_greater` is strictly greater, so the one-second nudge is what
    // keeps an episode airing exactly at midnight from falling between two
    // days — excluded from this one for equalling its start, and from the
    // previous one for that day's inclusive `airingAt_lesser`.
    final start = from.toUtc().millisecondsSinceEpoch ~/ 1000 - 1;
    final end = to.toUtc().millisecondsSinceEpoch ~/ 1000;
    final out = <AnilistScheduledAiring>[];

    for (var page = 1; page <= 10; page++) {
      final data = await _run(
        gql,
        variables: {'start': start, 'end': end, 'page': page},
      );
      final pageData = data['Page'];
      if (pageData is! Map) break;

      final schedules = pageData['airingSchedules'];
      if (schedules is List) {
        for (final raw in schedules.whereType<Map>()) {
          final airing = AnilistScheduledAiring.fromJson(
            raw.cast<String, dynamic>(),
          );
          if (airing == null) continue;
          if (!adult && airing.media.isAdult) continue;
          out.add(airing);
        }
      }

      final info = pageData['pageInfo'];
      final hasNext = info is Map && info['hasNextPage'] == true;
      if (!hasNext) break;
    }
    return out;
  }

  /// The viewer's own entry for one title, or null if it is not on their list.
  ///
  /// Read before every automatic write so progress is never moved BACKWARDS:
  /// a rewatch, a second device, or a partly-watched episode would otherwise
  /// overwrite a higher number the account already holds.
  Future<AnilistEntryState?> entryState({
    required String token,
    required int mediaId,
  }) async {
    // No type: the id is enough, and a manga id under `type: ANIME` is a
    // null Media — which read as "not on the list" for every manga title.
    const query = '''
      query (\$mediaId: Int) {
        Media(id: \$mediaId) {
          episodes
          chapters
          mediaListEntry { id progress status score(format: POINT_10) }
        }
      }
    ''';
    final data = await _run(
      query,
      variables: {'mediaId': mediaId},
      token: token,
    );
    final media = data['Media'];
    if (media is! Map) return null;
    final entry = media['mediaListEntry'];
    return AnilistEntryState(
      onList: entry is Map,
      entryId: entry is Map ? (entry['id'] as num?)?.toInt() : null,
      progress: entry is Map ? (entry['progress'] as num?)?.toInt() ?? 0 : 0,
      status: entry is Map ? entry['status'] as String? : null,
      score: entry is Map ? (entry['score'] as num?)?.toInt() : null,
      // Chapters for a manga: "progress" counts whichever the title has.
      totalEpisodes:
          (media['episodes'] as num?)?.toInt() ??
          (media['chapters'] as num?)?.toInt(),
    );
  }

  /// Puts a title on the viewer's list, leaving an existing entry alone.
  ///
  /// SaveMediaListEntry is an UPSERT. Sending progress 0 and PLANNING for a
  /// media the viewer is already twelve episodes into would reset both — on
  /// their real account, with no undo. So this reads first and refuses to
  /// write over an entry that exists, and never sends progress at all: the
  /// caller's own "is it on the list" check can be stale or, worse, false
  /// simply because the library failed to load.
  ///
  /// Returns null when the title was already there.
  Future<AnilistSaveResult?> addToList({
    required String token,
    required int mediaId,
    AnilistStatus status = AnilistStatus.planning,
  }) async {
    // `entryState` answers for every title AniList knows, on the list or
    // not — `onList` is the flag. Testing the object for null here meant a
    // title not yet on the list was read as already there, and nothing was
    // ever written.
    final existing = await entryState(token: token, mediaId: mediaId);
    if (existing?.onList ?? false) return null;
    return saveProgress(token: token, mediaId: mediaId, status: status.value);
  }

  /// Takes a title off the viewer's list entirely.
  ///
  /// [entryId] is the LIST ENTRY id, not the media id — AniList deletes by the
  /// row, and passing a media id here silently deletes nothing (or somebody
  /// else's row, if it happens to collide).
  ///
  /// A missing entry counts as success: the caller wanted it gone, and it is.
  Future<void> deleteEntry({
    required String token,
    required int entryId,
  }) async {
    const mutation = '''
      mutation (\$id: Int) {
        DeleteMediaListEntry(id: \$id) {
          deleted
        }
      }
    ''';
    final data = await _run(mutation, variables: {'id': entryId}, token: token);
    final result = data['DeleteMediaListEntry'];
    if (result is Map && result['deleted'] == false) {
      throw const AnilistException('AniList did not remove the entry');
    }
  }

  /// Writes progress back to AniList.
  ///
  /// [progress] is an episode COUNT, not an index — AniList means "episodes
  /// finished", so passing a zero-based index silently reports one episode less
  /// than the viewer actually watched.
  ///
  /// Returns what AniList stored, which is not always what was sent: it clamps
  /// progress to the episode total and flips status to COMPLETED on the last
  /// episode. Echoing the server's answer keeps the UI from showing a number
  /// the account does not actually hold.
  Future<AnilistSaveResult> saveProgress({
    required String token,
    required int mediaId,
    // Optional so a status-only write leaves the viewer's position untouched.
    // The mutation omits the argument entirely rather than sending null, which
    // AniList would take as "set it to nothing".
    int? progress,
    String? status,
    // Out of 10, the way the page shows it; AniList converts to whatever
    // scale the account uses.
    int? score,
  }) async {
    const mutation = '''
      mutation (\$mediaId: Int, \$progress: Int, \$status: MediaListStatus, \$score: Float) {
        SaveMediaListEntry(mediaId: \$mediaId, progress: \$progress, status: \$status, score: \$score) {
          id
          progress
          status
          score(format: POINT_10)
        }
      }
    ''';
    final data = await _run(
      mutation,
      variables: {
        'mediaId': mediaId,
        'progress': ?progress,
        'status': ?status,
        'score': ?score?.toDouble(),
      },
      token: token,
    );
    final saved = data['SaveMediaListEntry'];
    if (saved is! Map) {
      throw const AnilistException('AniList did not save the change');
    }
    return AnilistSaveResult(
      entryId: (saved['id'] as num?)?.toInt(),
      progress: (saved['progress'] as num?)?.toInt() ?? progress ?? 0,
      status:
          saved['status'] as String? ?? status ?? AnilistStatus.current.value,
      score: (saved['score'] as num?)?.toInt() ?? score,
    );
  }
}

/// What AniList actually stored after a write.
class AnilistSaveResult {
  const AnilistSaveResult({
    required this.progress,
    required this.status,
    this.entryId,
    this.score,
  });
  final int progress;
  final String status;
  final int? entryId;
  final int? score;
}

/// The viewer's current position on one title, as AniList holds it.
class AnilistEntryState {
  const AnilistEntryState({
    required this.onList,
    required this.progress,
    this.status,
    this.totalEpisodes,
    this.entryId,
    this.score,
  });

  final bool onList;
  final int progress;
  final String? status;

  /// Episodes for an anime, chapters for a manga — whatever progress counts.
  final int? totalEpisodes;

  /// The list row's own id, which is what a delete takes.
  final int? entryId;

  /// Out of 10. Null or 0 when unscored.
  final int? score;

  /// The same entry after a write. Null keeps what is there, so this never
  /// takes a title off the list.
  AnilistEntryState copyWith({int? progress, String? status, int? score}) =>
      AnilistEntryState(
        onList: onList,
        progress: progress ?? this.progress,
        status: status ?? this.status,
        totalEpisodes: totalEpisodes,
        entryId: entryId,
        score: score ?? this.score,
      );
}

class AnilistException implements Exception {
  const AnilistException(
    this.message, {
    this.rateLimited = false,
    this.outage = false,
    this.retryAfter,
  });
  final String message;

  /// AniList refused on its request budget, not because anything is wrong.
  /// Callers can say "try again in a moment" rather than "it failed".
  final bool rateLimited;

  /// AniList is refusing everyone, so trying again now cannot work.
  final bool outage;

  /// How long until the window reopens, when AniList said.
  ///
  /// Without it the screen offers a Try again that is certain to be refused
  /// again, which reads as the feature being broken rather than busy.
  final Duration? retryAfter;

  @override
  String toString() => message;
}
