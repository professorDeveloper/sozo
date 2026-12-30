import 'package:flutter_test/flutter_test.dart';

import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/data/models/detail_model.dart';
import 'package:soplay/features/detail/domain/services/catalogue_detail.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/presentation/widgets/tracking_row.dart';

void main() {
  group('detailFromAnilist', () {
    final detail = AnilistMediaDetail(
      media: const AnilistMedia(
        id: 154587,
        idMal: 52991,
        romajiTitle: 'Sousou no Frieren',
        englishTitle: 'Frieren: Beyond Journey\'s End',
        description: 'The demon king is dead.<br><i>What now?</i>',
        episodes: 28,
        seasonYear: 2023,
        format: 'TV',
        status: 'FINISHED',
        siteUrl: 'https://anilist.co/anime/154587',
        nextAiring: AnilistAiring(episode: 29, airingAt: 1800000000),
      ),
      meanScore: 91,
      rankText: '#1 of all time',
      studio: 'Madhouse',
      source: 'MANGA',
      durationMinutes: 24,
      countryOfOrigin: 'JP',
      genres: const ['Adventure', 'Fantasy'],
      tags: const ['Elf', 'Magic'],
      characters: const [
        AnilistCharacter(
          name: 'Frieren',
          image: 'f.png',
          voiceActor: 'Tanezaki Atsumi',
        ),
        AnilistCharacter(name: '', image: ''),
      ],
      recommendations: const [
        AnilistMedia(
          id: 1,
          romajiTitle: 'Mushishi',
          averageScore: 87,
          seasonYear: 2005,
        ),
      ],
    );

    test('keeps the character and the voice actor apart', () {
      final c = detailFromAnilist(detail).cast.single;
      // The person, because this is what the actor page searches for. It used
      // to be "Frieren · Tanezaki Atsumi", which no backend has anybody under.
      expect(c.name, 'Tanezaki Atsumi');
      expect(c.searchName, 'Tanezaki Atsumi');
      expect(c.lookupName, 'Tanezaki Atsumi');
      expect(c.lookupName, isNot(contains('·')));
      expect(c.role, 'Frieren');
      expect(c.isCharacter, isFalse);
      // The picture is still the character's face.
      expect(c.image, 'f.png');
    });

    test('a character with no voice actor stays single-line', () {
      final d = detailFromAnilist(
        AnilistMediaDetail(
          media: detail.media,
          characters: const [AnilistCharacter(name: 'Fern', image: 'p.png')],
        ),
      );
      expect(d.cast.single.name, 'Fern');
      expect(d.cast.single.role, isNull);
      expect(d.cast.single.lookupName, 'Fern');
      expect(d.cast.single.isCharacter, isTrue);
    });

    test('reads as an AniList page with the record in facts', () {
      final d = detailFromAnilist(detail);
      expect(d.provider, 'cat:anilist');
      expect(d.contentUrl, 'https://anilist.co/anime/154587');
      expect(d.title, 'Frieren: Beyond Journey\'s End');
      expect(d.description, 'The demon king is dead.\nWhat now?');
      expect(d.duration, '24 min');
      expect(d.country, 'Japan');
      expect(d.isSerial, isTrue);
      expect(d.cast.single.name, 'Tanezaki Atsumi');
      expect(d.related.single.provider, 'cat:anilist');
      expect(d.related.single.rating, 9);

      final r = d.record!;
      expect(r.anilistId, 154587);
      expect(r.malId, 52991);
      expect(r.score, 9.1);
      expect(r.nextEpisode, 29);
      expect(r.tags, ['Elf', 'Magic']);
      expect(
        {for (final f in r.facts) f.labelKey: f.value},
        {
          'detail.about_studio': 'Madhouse',
          'detail.about_source': 'Manga',
          'detail.about_episodes': '28',
          'detail.about_rank': '#1 of all time',
          'detail.about_status': 'Finished',
          'detail.about_format': 'TV',
        },
      );
    });

    test('plays from the resolved source when there is one', () {
      const via = CatalogueLink(
        providerId: 'an:allanime',
        providerName: 'AllAnime',
        contentUrl: 'https://allanime.to/frieren',
      );
      final d = detailFromAnilist(detail, via: via);
      expect(d.provider, 'an:allanime');
      expect(d.contentUrl, 'https://allanime.to/frieren');
      // The record still says where the page came from.
      expect(d.record!.anilistId, 154587);
      final unresolved = detailFromAnilist(detail);
      expect(d.record!.catalogueId, unresolved.provider);
      expect(d.record!.contentUrl, unresolved.contentUrl);
    });
  });

  group('detailFromTmdb', () {
    final json = <String, dynamic>{
      'provider': 'tmdb',
      'contentId': '1399',
      'contentUrl': '/tv/1399',
      'title': 'Game of Thrones',
      'description': 'Seven noble families fight.',
      'year': 2011,
      'isSerial': true,
      'genres': ['Drama'],
      'related': [
        {'title': 'Rome', 'contentUrl': '/tv/3', 'provider': 'tmdb'},
      ],
      'extra': {
        'voteAverage': 8.45,
        'status': 'Ended',
        'tagline': 'Winter Is Coming',
        'about': {
          'studio': 'Revolution Sun Studios',
          'network': 'HBO',
          'budget': 0,
          'revenue': null,
          'collection': null,
          'seasons': 8,
          'episodes': 73,
          'nextEpisode': {'number': 1, 'season': 9, 'airDate': '2030-01-05'},
        },
      },
    };

    test('keeps the provider page and adds the record on top', () {
      final d = detailFromTmdb(json);
      expect(d.provider, 'cat:tmdb');
      expect(d.contentUrl, '/tv/1399');
      expect(d.description, 'Winter Is Coming\n\nSeven noble families fight.');
      expect(d.related.single.provider, 'cat:tmdb');

      final r = d.record!;
      expect(r.tmdbId, 1399);
      expect(r.catalogueId, 'cat:tmdb');
      expect(r.contentUrl, '/tv/1399');
      expect(r.score, 8.45);
      expect(r.nextEpisode, 1);
      expect(r.nextAiringAt, DateTime(2030, 1, 5));
      expect(r.nextAiringIsDateOnly, isTrue);
      expect(r.nextSeason, 9);
      expect(
        {for (final f in r.facts) f.labelKey: f.value},
        {
          'detail.about_studio': 'Revolution Sun Studios',
          'detail.about_network': 'HBO',
          'detail.about_seasons': '8',
          'detail.about_episodes': '73',
          'detail.about_status': 'Ended',
        },
      );
    });

    test('the cast can be looked up by their TMDB ids', () {
      final d = detailFromTmdb({
        ...json,
        'cast': [
          {'id': '1223786', 'name': 'Emilia Clarke'},
        ],
      });
      expect(d.cast.single.tmdbPersonId, 1223786);
    });

    test('a title nobody has rated has no score', () {
      final d = detailFromTmdb({
        ...json,
        'extra': {'voteAverage': 0},
      });
      expect(d.record!.score, isNull);
    });

    test('Japanese animation is known from the record itself', () {
      bool? anime(String? language, List<String> genres) => detailFromTmdb({
        ...json,
        'genres': genres,
        'extra': {
          'about': {'originalLanguage': language},
        },
      }).isAnime;
      expect(anime('ja', ['Animation', 'Drama']), isTrue);
      expect(anime('ja', ['Drama']), isFalse);
      expect(anime('en', ['Animation']), isFalse);
      expect(anime(null, ['Animation']), isNull);
    });

    test('money is shortened and only shown when it is known', () {
      final film = Map<String, dynamic>.from(json)
        ..['isSerial'] = false
        ..['extra'] = {
          'about': {
            'budget': 165000000,
            'revenue': 1046000000,
            'collection': 'The Dark Knight Collection',
          },
        };
      final facts = {
        for (final f in detailFromTmdb(film).record!.facts) f.labelKey: f.value,
      };
      expect(facts['detail.about_budget'], r'$165M');
      expect(facts['detail.about_box_office'], r'$1.0B');
      expect(facts['detail.about_collection'], 'The Dark Knight Collection');
      expect(facts.containsKey('detail.about_status'), isFalse);
    });

    test('a page without a record section still builds', () {
      final bare = Map<String, dynamic>.from(json)..remove('extra');
      final d = detailFromTmdb(bare);
      expect(d.title, 'Game of Thrones');
      expect(d.record!.facts, isEmpty);
      expect(d.record!.score, isNull);
    });
  });

  test('AniList words are readable, initialisms stay initialisms', () {
    String format(String raw) => detailFromAnilist(
      AnilistMediaDetail(media: AnilistMedia(id: 1, format: raw)),
    ).record!.facts.single.value;
    expect(format('TV'), 'TV');
    expect(format('TV_SHORT'), 'TV short');
    expect(format('OVA'), 'OVA');
    expect(format('MOVIE'), 'Movie');
    expect(format('NOT_YET_RELEASED'), 'Not yet released');
  });

  group('TrackingRow.applies', () {
    final tmdb = <String, dynamic>{
      'contentId': '1',
      'contentUrl': '/tv/1',
      'title': 'T',
      'genres': ['Animation'],
      'extra': {'about': {}},
    };

    test('the trackers are for AniList pages only', () {
      expect(TrackingRow.applies(detailFromTmdb(tmdb)), isFalse);
      final anime = detailFromAnilist(
        const AnilistMediaDetail(media: AnilistMedia(id: 1)),
      );
      expect(TrackingRow.applies(anime), isTrue);
      expect(TrackingRow.malApplies(anime), isTrue);
    });

    test('MyAnimeList stays off a manga page', () {
      final manga = detailFromAnilist(
        const AnilistMediaDetail(
          media: AnilistMedia(id: 30002, type: 'MANGA', chapters: 380),
        ),
      );
      expect(TrackingRow.applies(manga), isTrue);
      expect(TrackingRow.malApplies(manga), isFalse);
    });
  });

  group('a manga from AniList', () {
    test('is a manga page: manga url, chapters, the manga shelf', () {
      final d = detailFromAnilist(
        const AnilistMediaDetail(
          media: AnilistMedia(
            id: 30002,
            type: 'MANGA',
            romajiTitle: 'Berserk',
            chapters: 380,
            volumes: 41,
            format: 'MANGA',
          ),
        ),
      );
      expect(d.provider, 'cat:anilist-manga');
      expect(d.contentUrl, 'https://anilist.co/manga/30002');
      expect(d.isSerial, isTrue);
      expect(d.record!.isManga, isTrue);
      final facts = {for (final f in d.record!.facts) f.labelKey: f.value};
      expect(facts['detail.about_chapters'], '380');
      expect(facts['detail.about_volumes'], '41');
      expect(facts.containsKey('detail.about_episodes'), isFalse);
    });

    test('a light novel is the novel shelf', () {
      final d = detailFromAnilist(
        const AnilistMediaDetail(
          media: AnilistMedia(id: 1, type: 'MANGA', format: 'NOVEL'),
        ),
      );
      expect(d.provider, 'cat:anilist-novel');
    });
  });

  group('anilistIdFrom', () {
    test('prefers the card id, falls back to the url', () {
      expect(anilistIdFrom('https://anilist.co/anime/1', externalId: '7'), 7);
      expect(anilistIdFrom('https://anilist.co/anime/154587'), 154587);
      expect(anilistIdFrom('https://anilist.co/manga/30002'), 30002);
      expect(anilistIdFrom('/tv/1399'), isNull);
    });
  });

  test('the wide picture survives, from a source and from TMDB', () {
    const banner = 'https://image.tmdb.org/t/p/w1280/wide.jpg';
    final json = {
      'contentUrl': 'https://www.themoviedb.org/movie/1',
      'title': 'T',
      'banner': banner,
    };
    expect(DetailModel.fromJson(json).banner, banner);
    expect(detailFromTmdb(json).banner, banner);
    expect(DetailModel.fromJson({...json, 'banner': ''}).banner, isNull);
  });
}
