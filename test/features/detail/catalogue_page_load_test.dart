// How a catalogue title (AniList, TMDB) loads and loads again: the record and
// the source come apart, and neither may take the other off the page.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/domain/services/record_memo.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/detail/presentation/blocs/detail_bloc/detail_bloc.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';

const _url = 'https://anilist.co/anime/154587';
const _found = CatalogueLink(
  providerId: 'src',
  providerName: 'Source',
  contentUrl: 'https://src.test/frieren',
);
const _other = CatalogueLink(
  providerId: 'other',
  providerName: 'Other',
  contentUrl: 'https://other.test/frieren',
);

final _hint = MovieEntity(
  externalId: '154587',
  title: 'Frieren',
  description: '',
  slug: '',
  url: _url,
  provider: 'cat:anilist',
  thumbnail: null,
  year: 2023,
  rating: null,
  qualities: null,
  category: 'anime',
  altTitles: const ['Sousou no Frieren'],
);

class _Api implements AnilistApi {
  int calls = 0;
  bool up = true;
  Completer<void>? hold;

  @override
  Future<AnilistMediaDetail?> mediaDetail(int id, {String? type}) async {
    calls++;
    await hold?.future;
    if (!up) throw Exception('SocketException: no route');
    return AnilistMediaDetail(
      media: AnilistMedia(
        id: id,
        type: 'ANIME',
        romajiTitle: 'Sousou no Frieren',
        englishTitle: 'Frieren',
        nativeTitle: 'Souso no Furiren',
        episodes: 28,
        seasonYear: 2023,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Resolver implements CatalogueResolver {
  CatalogueLink? kept;
  CatalogueResolution? search;
  Completer<void>? hold;
  final hints = <MovieEntity?>[];
  int forgotten = 0;

  @override
  CatalogueLink? remembered(String catalogueId, String contentUrl) => kept;

  @override
  Future<CatalogueResolution> locate({
    required String catalogueId,
    required String contentUrl,
    required MovieEntity? hint,
  }) async {
    final catalogue = Catalogue.fromId(catalogueId);
    if (kept != null) {
      return CatalogueResolution(
        catalogue: catalogue,
        link: kept,
        settled: true,
      );
    }
    if (hint == null) {
      return CatalogueResolution(
        catalogue: catalogue,
        miss: CatalogueMiss.nothingToSearch,
      );
    }
    hints.add(hint);
    await hold?.future;
    return search ??
        CatalogueResolution(
          catalogue: catalogue,
          miss: CatalogueMiss.notCarried,
        );
  }

  @override
  Future<void> forget(String catalogueId, String contentUrl) async =>
      forgotten++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Source implements DetailRepository {
  String? error;
  final fresh = <bool>[];

  @override
  Future<Result<DetailEntity>> getDetail(
    String contentUrl, {
    String? provider,
    bool fresh = false,
  }) async {
    this.fresh.add(fresh);
    final error = this.error;
    if (error != null) return Failure(Exception(error));
    return Success(
      DetailEntity(
        provider: provider ?? '',
        contentId: '1',
        contentUrl: contentUrl,
        title: 'From the source',
        description: '',
        thumbnail: null,
        year: null,
        duration: null,
        country: null,
        director: null,
        genres: const [],
        cast: const [],
        likes: 0,
        dislikes: 0,
        isSerial: true,
        isFavorited: null,
        screenshots: const [],
        related: const [],
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Api api;
  late _Resolver resolver;
  late _Source source;

  setUp(() {
    api = _Api();
    resolver = _Resolver();
    source = _Source();
  });

  DetailBloc bloc({
    RecordMemo<AnilistMediaDetail>? records,
    Future<bool> Function()? isOffline,
  }) => DetailBloc(
    useCase: GetDetailUseCase(source),
    resolver: resolver,
    anilist: api,
    records: records,
    isOffline: isOffline,
  );

  DetailLoad open({MovieEntity? hint, bool silent = false}) =>
      DetailLoad(_url, provider: 'cat:anilist', hint: hint, silent: silent);

  bool settled(DetailState s) =>
      s is DetailError || (s is DetailLoaded && !s.resolving);

  Future<List<DetailState>> run(DetailBloc bloc, DetailLoad event) async {
    final seen = <DetailState>[];
    final sub = bloc.stream.listen(seen.add);
    final end = bloc.stream.firstWhere(settled);
    bloc.add(event);
    await end;
    await pumpEventQueue();
    await sub.cancel();
    return seen;
  }

  test('pulling to refresh asks the source again, opening does not', () async {
    final page = bloc();
    addTearDown(page.close);
    const plain = DetailLoad('https://source/plain', provider: 'src');
    await run(page, plain);
    await run(
      page,
      DetailLoad(plain.contentUrl, provider: plain.provider, silent: true),
    );
    expect(source.fresh, [false, true]);
  });

  group('pull to refresh', () {
    test('keeps the source and the record', () async {
      resolver.kept = _found;
      final page = bloc();
      await run(page, open(hint: _hint));

      final seen = await run(page, open(hint: _hint, silent: true));
      final after = seen.single as DetailLoaded;
      expect(after.via?.providerId, 'src');
      expect(after.detail.contentUrl, _found.contentUrl);
      expect(after.detail.record, isNotNull);
      expect(after.detail.title, 'Frieren');
      expect(after.reloadError, isNull);
      expect(api.calls, 2);
      await page.close();
    });

    test('looks for a source again when there is none', () async {
      final page = bloc();
      final first = await run(page, open(hint: _hint));
      expect((first.last as DetailLoaded).miss, CatalogueMiss.notCarried);

      resolver.kept = _found;
      final seen = await run(page, open(hint: _hint, silent: true));
      expect((seen.first as DetailLoaded).resolving, isTrue);
      expect((seen.first as DetailLoaded).miss, isNull);
      expect((seen.last as DetailLoaded).via?.providerId, 'src');
      expect((seen.last as DetailLoaded).settled, isTrue);
      await page.close();
    });

    test('that fails says so over the page as it was', () async {
      resolver.kept = _found;
      final page = bloc();
      await run(page, open(hint: _hint));

      api.up = false;
      final seen = await run(page, open(hint: _hint, silent: true));
      final after = seen.single as DetailLoaded;
      expect(after.reloadError, isNotNull);
      expect(after.via?.providerId, 'src');
      expect(after.detail.record, isNotNull);
      await page.close();
    });

    test('keeps a weak match when the search for it now fails', () async {
      resolver.search = const CatalogueResolution(
        catalogue: null,
        link: _found,
      );
      final page = bloc();
      final first = await run(page, open(hint: _hint));
      expect((first.last as DetailLoaded).settled, isFalse);

      resolver.search = null;
      final seen = await run(page, open(hint: _hint, silent: true));
      expect((seen.last as DetailLoaded).via?.providerId, 'src');
      await page.close();
    });

    test('of a plain title that fails keeps the title', () async {
      final page = bloc();
      const plain = 'https://src.test/a';
      await run(page, const DetailLoad(plain, provider: 'src'));
      source.error = 'the source is down';
      final seen = await run(
        page,
        const DetailLoad(plain, provider: 'src', silent: true),
      );
      final after = seen.single as DetailLoaded;
      expect(after.detail.contentUrl, plain);
      expect(after.reloadError, 'the source is down');
      await page.close();
    });
  });

  test('a source picked by hand while the search runs is the answer', () async {
    resolver.hold = Completer<void>();
    final page = bloc();
    page.add(open(hint: _hint));
    await page.stream.firstWhere((s) => s is DetailLoaded && s.resolving);

    // The same search again would answer nothing new.
    page.add(open(hint: _hint, silent: true));
    await pumpEventQueue();
    expect(resolver.hints, hasLength(1));

    resolver.kept = _other;
    page.add(open(hint: _hint, silent: true));
    final picked = await page.stream.firstWhere(settled) as DetailLoaded;
    expect(picked.via?.providerId, 'other');

    resolver.search = const CatalogueResolution(catalogue: null, link: _found);
    resolver.hold!.complete();
    await pumpEventQueue();
    expect((page.state as DetailLoaded).via?.providerId, 'other');
    await page.close();
  });

  group('what a source is searched by', () {
    test('a full hint goes out beside the record', () async {
      api.hold = Completer<void>();
      final page = bloc()..add(open(hint: _hint));
      await pumpEventQueue();
      expect(resolver.hints.single?.title, 'Frieren');
      api.hold!.complete();
      await page.stream.firstWhere(settled);
      await page.close();
    });

    for (final (what, hint) in [
      ('nothing', null),
      (
        'a name alone',
        MovieEntity.brief(title: 'Frieren', url: _url, provider: 'cat:anilist'),
      ),
    ]) {
      test('opened with $what, the record supplies it', () async {
        resolver.search = const CatalogueResolution(
          catalogue: null,
          link: _found,
          settled: true,
        );
        final page = bloc();
        final seen = await run(page, open(hint: hint));
        expect((seen.last as DetailLoaded).via?.providerId, 'src');
        final asked = resolver.hints.single!;
        expect(asked.title, 'Frieren');
        expect(asked.year, 2023);
        expect(asked.altTitles, ['Sousou no Frieren', 'Souso no Furiren']);
        await page.close();
      });
    }
  });

  group('a record that is late', () {
    test('does not hold up a source that is known', () {
      fakeAsync((time) {
        resolver.kept = _found;
        api.hold = Completer<void>();
        final page = bloc()..add(open(hint: _hint));
        time.elapse(const Duration(seconds: 3));
        expect(page.state, isA<DetailLoading>());
        time.elapse(const Duration(seconds: 2));
        final shown = page.state as DetailLoaded;
        expect(shown.detail.title, 'From the source');
        expect(shown.via?.providerId, 'src');

        // And the page does not change under the reader when it lands.
        api.hold!.complete();
        time.flushMicrotasks();
        expect(identical(page.state, shown), isTrue);
        page.close();
        time.flushMicrotasks();
      });
    });

    test('is waited for when there is no source to show instead', () {
      fakeAsync((time) {
        api.hold = Completer<void>();
        final page = bloc()..add(open(hint: _hint));
        time.elapse(const Duration(seconds: 12));
        expect(page.state, isA<DetailLoading>());
        api.hold!.complete();
        time.elapse(const Duration(seconds: 1));
        expect((page.state as DetailLoaded).detail.title, 'Frieren');
        page.close();
        time.flushMicrotasks();
      });
    });

    test('is waited for when the source fails too', () {
      fakeAsync((time) {
        resolver.kept = _found;
        source.error = 'the source is down';
        api.hold = Completer<void>();
        final page = bloc()..add(open(hint: _hint));
        time.elapse(const Duration(seconds: 6));
        expect(page.state, isA<DetailLoading>());
        api.hold!.complete();
        time.elapse(const Duration(seconds: 1));
        expect((page.state as DetailLoaded).via?.providerId, 'src');
        page.close();
        time.flushMicrotasks();
      });
    });
  });

  group('the record memo', () {
    test('serves the next page, and a refresh asks again', () async {
      resolver.kept = _found;
      final records = RecordMemo<AnilistMediaDetail>();
      final first = bloc(records: records);
      await run(first, open(hint: _hint));
      await first.close();

      final second = bloc(records: records);
      await run(second, open(hint: _hint));
      expect(api.calls, 1);
      await run(second, open(hint: _hint, silent: true));
      expect(api.calls, 2);
      await second.close();
    });

    test('forgets what is old, and the oldest when it is full', () {
      var now = DateTime(2027);
      final memo = RecordMemo<String>(size: 2, now: () => now);
      memo
        ..put('a', '1')
        ..put('b', '2')
        ..put('c', '3');
      expect(memo.get('a'), isNull);
      expect(memo.get('b'), '2');
      now = now.add(const Duration(minutes: 11));
      expect(memo.get('b'), isNull);
    });
  });

  group('neither the record nor the source answers', () {
    setUp(() {
      api.up = false;
      resolver.kept = _found;
    });

    test('the link is dropped, and the error names the source', () async {
      source.error = 'HTTP 404';
      final page = bloc();
      final seen = await run(page, open(hint: _hint));
      expect((seen.last as DetailError).provider, 'src');
      expect(resolver.forgotten, 1);
      await page.close();
    });

    test('a challenge or a missing network does not drop it', () async {
      source.error = 'Failed to bypass Cloudflare';
      final page = bloc();
      await run(page, open(hint: _hint));
      expect(resolver.forgotten, 0);
      await page.close();

      source.error = 'SocketException: no route';
      final offline = bloc(isOffline: () async => true);
      await run(offline, open(hint: _hint));
      expect(resolver.forgotten, 0);
      await offline.close();
    });
  });

  test(
    'a weak match is filed as the catalogue title, a sure one is not',
    () async {
      resolver.search = const CatalogueResolution(
        catalogue: null,
        link: _found,
      );
      final weak = bloc();
      final seen = await run(weak, open(hint: _hint));
      final loaded = seen.last as DetailLoaded;
      expect(loaded.detail.contentUrl, _found.contentUrl);
      expect(loaded.filedAs?.provider, 'cat:anilist');
      expect(loaded.filedAs?.contentUrl, contains('anilist.co/anime/154587'));
      await weak.close();

      resolver.kept = _found;
      final sure = bloc();
      final sureSeen = await run(sure, open(hint: _hint));
      expect((sureSeen.last as DetailLoaded).filedAs, isNull);
      await sure.close();
    },
  );
}
