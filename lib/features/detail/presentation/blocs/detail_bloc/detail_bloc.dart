import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/cloudflare/cloudflare_solver.dart'
    show isCloudflareError;
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/services/catalogue_detail.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/domain/services/record_memo.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/download/domain/repositories/offline_title_repository.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';

part 'detail_event.dart';
part 'detail_state.dart';

class DetailBloc extends Bloc<DetailEvent, DetailState> {
  final GetDetailUseCase useCase;

  /// Null only in tests that never open a catalogue title.
  final CatalogueResolver? resolver;
  final AnilistApi? anilist;

  /// AniList's recent answers, shared between pages. Null in tests.
  final RecordMemo<AnilistMediaDetail>? records;

  /// Fetches TMDB's record for a catalogue url. Null in tests.
  final Future<Map<String, dynamic>> Function(String contentUrl)? tmdbDetail;

  /// The saved copy of a downloaded title. Null in tests that never go
  /// offline.
  final OfflineTitleRepository? offline;

  /// True when the device has no network at all, so a title with a saved copy
  /// opens from it without waiting for a request that cannot succeed.
  final Future<bool> Function()? isOffline;

  /// How long a catalogue's record may hold up a title whose source is known.
  static const Duration recordPatience = Duration(seconds: 4);

  DetailBloc({
    required this.useCase,
    this.resolver,
    this.anilist,
    this.records,
    this.tmdbDetail,
    this.offline,
    this.isOffline,
  }) : super(const DetailInitial()) {
    on<DetailLoad>(_onLoad);
  }

  int _run = 0;

  /// The last record this page had, for a reload whose own request fails.
  _Record? _record;

  Future<void> _onLoad(DetailLoad event, Emitter<DetailState> emit) async {
    // A silent reload keeps whatever is on screen until the new record
    // arrives. Only honoured when there is something to keep: a refresh that
    // somehow runs over an error or an empty page still shows the skeleton,
    // because leaving the reader on an error while the request runs says
    // nothing at all.
    final before = state;
    final kept = event.silent && before is DetailLoaded ? before : null;
    // The search is already out, and answers this too, unless a source has
    // been picked by hand since.
    if (kept != null &&
        kept.resolving &&
        resolver?.remembered(event.provider ?? '', event.contentUrl) == null) {
      return;
    }

    final run = ++_run;
    void send(DetailState next) {
      if (run == _run) emit(next);
    }

    if (kept == null) send(const DetailLoading());

    final catalogue = Catalogue.fromId(event.provider);
    if (catalogue != null) {
      final resolver = this.resolver;
      if (resolver == null) {
        send(const DetailError('catalogue.no_resolver'));
        return;
      }
      await _loadFromCatalogue(catalogue, event, resolver, kept, send);
      return;
    }

    final saved = offline?.get(event.contentUrl);
    if (kept == null && saved != null && await _noNetwork()) {
      send(DetailLoaded(saved.toDetail(), offline: true));
      return;
    }

    final result = await useCase(
      event.contentUrl,
      provider: event.provider,
      fresh: event.silent,
    );
    switch (result) {
      case Success(:final value):
        send(DetailLoaded(value));
        await offline?.noteDetail(value);
      case Failure(:final error):
        final message = _messageOf(error);
        if (kept != null) {
          send(kept._again(reloadError: message));
          return;
        }
        if (saved != null) {
          send(DetailLoaded(saved.toDetail(), offline: true));
          return;
        }
        send(DetailError(message, provider: event.provider));
    }
  }

  Future<bool> _noNetwork() async => await isOffline?.call() ?? false;

  static String _messageOf(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  /// A catalogue title: the record and the source, side by side.
  ///
  /// AniList's page is AniList's — the words, the poster, the score, the
  /// cast — and the source found for it is only where the episodes come from.
  /// The two are fetched together rather than in turn, because neither needs
  /// the other to start, and the page should not wait twice.
  ///
  /// With no source the page still shows, with a "find a source" in place of
  /// Play: a title you cannot play yet is still a title you can read about,
  /// save, and track.
  ///
  /// A record that is late does not hold up a source that is known: the page
  /// is then the source's own, and a later reload brings the record.
  Future<void> _loadFromCatalogue(
    Catalogue catalogue,
    DetailLoad event,
    CatalogueResolver resolver,
    DetailLoaded? kept,
    void Function(DetailState) send,
  ) async {
    if (kept != null && kept.via == null) send(kept._again(resolving: true));

    final asked = _askRecord(catalogue, event);
    final resolution = _locate(catalogue, event, resolver, asked);
    var record = await _inTime(asked, resolution);
    var stale = false;
    if (record == null && kept != null) {
      // A refresh with no other source to show can wait for its record.
      final link = (await resolution).link;
      if (link == null || link.contentUrl == kept.via?.contentUrl) {
        record = await asked;
        stale = record == null;
      }
      record ??= _record;
    }
    if (record == null) {
      await _loadFromSource(event, resolver, asked, resolution, kept, send);
      return;
    }
    _record = record;
    // The record alone, straight away: everything the catalogue knows is
    // here, and the search for a source is always the slower of the two.
    if (kept == null) send(DetailLoaded(record.page(null), resolving: true));
    _sendRecord(record, await resolution, kept, send, stale: stale);
  }

  void _sendRecord(
    _Record record,
    CatalogueResolution found,
    DetailLoaded? kept,
    void Function(DetailState) send, {
    bool stale = false,
  }) {
    // A weak match is searched for again every time, and that search failing
    // is no reason to take Play away.
    final link = found.link ?? kept?.via;
    final settled = found.link == null ? kept?.settled ?? false : found.settled;
    send(
      DetailLoaded(
        record.page(link),
        via: link,
        miss: link == null ? found.miss : null,
        settled: settled,
        filedAs: link == null || settled ? null : record.page(null),
        reloadError: stale ? 'general.error' : null,
      ),
    );
  }

  Future<_Record?> _askRecord(Catalogue catalogue, DetailLoad event) async {
    try {
      // All three AniList shelves: the anime one and the two readers.
      final anilist = this.anilist;
      if (catalogue.isAnilist && anilist != null) {
        final id = anilistIdFrom(
          event.contentUrl,
          externalId: event.hint?.externalId,
        );
        if (id == null) return null;
        final type = catalogue.mode == ContentMode.video ? 'ANIME' : 'MANGA';
        final key = '$type:$id';
        // A pull to refresh asks again, unless the page never got a record.
        final held = event.silent && _record != null ? null : records?.get(key);
        final media = held ?? await anilist.mediaDetail(id, type: type);
        if (media == null) return null;
        if (held == null) records?.put(key, media);
        final m = media.media;
        return _Record(
          (via) => detailFromAnilist(media, via: via),
          names: [?m.romajiTitle, ?m.englishTitle, ?m.nativeTitle],
        );
      }
      final tmdb = tmdbDetail;
      if (catalogue == Catalogue.tmdb && tmdb != null) {
        final json = await tmdb(event.contentUrl);
        return _Record((via) => detailFromTmdb(json, via: via));
      }
    } catch (_) {}
    return null;
  }

  /// `locate` rather than `resolve`: it also says why it found nothing, and
  /// each reason asks something else of the reader.
  Future<CatalogueResolution> _locate(
    Catalogue catalogue,
    DetailLoad event,
    CatalogueResolver resolver,
    Future<_Record?> asked,
  ) async {
    Future<CatalogueResolution> locate(MovieEntity? hint) => resolver.locate(
      catalogueId: catalogue.id,
      contentUrl: event.contentUrl,
      hint: hint,
    );
    try {
      final hint = event.hint;
      if (hint != null && (hint.year != null || hint.altTitles.isNotEmpty)) {
        return await locate(hint);
      }
      // Opened from a list, a notification or a link: a name at most. The
      // record has the year and the other names a search needs.
      final known = await locate(null);
      if (known.found) return known;
      return await locate((await asked)?.hint ?? hint);
    } catch (_) {
      return CatalogueResolution(
        catalogue: catalogue,
        miss: CatalogueMiss.sourcesUnreachable,
      );
    }
  }

  /// The record, or null when it failed, or is late and the source is known.
  static Future<_Record?> _inTime(
    Future<_Record?> asked,
    Future<CatalogueResolution> resolution,
  ) async {
    final overtaken = Completer<_Record?>();
    final timer = Timer(recordPatience, () async {
      if ((await resolution).found) overtaken.complete(null);
    });
    try {
      return await Future.any([asked, overtaken.future]);
    } finally {
      timer.cancel();
    }
  }

  Future<void> _loadFromSource(
    DetailLoad event,
    CatalogueResolver resolver,
    Future<_Record?> asked,
    Future<CatalogueResolution> resolution,
    DetailLoaded? kept,
    void Function(DetailState) send,
  ) async {
    final found = await resolution;
    final via = found.link ?? kept?.via;
    if (via == null) {
      send(DetailError((found.miss ?? CatalogueMiss.notCarried).messageKey));
      return;
    }
    final settled = found.link == null ? kept?.settled ?? false : found.settled;
    final result = await useCase(
      via.contentUrl,
      provider: via.providerId,
      fresh: event.silent,
    );
    switch (result) {
      case Success(:final value):
        send(DetailLoaded(value, via: via, settled: settled));
        await offline?.noteDetail(value);
      case Failure(:final error):
        final message = _messageOf(error);
        if (kept != null) {
          send(kept._again(reloadError: message));
          return;
        }
        final saved = offline?.get(via.contentUrl);
        if (saved != null) {
          send(
            DetailLoaded(
              saved.toDetail(),
              via: via,
              offline: true,
              settled: settled,
            ),
          );
          return;
        }
        final late = await asked;
        if (late != null) {
          _record = late;
          _sendRecord(late, found, kept, send);
          return;
        }
        // A remembered link that no longer loads should not be tried again
        // next time: the source may have moved the title or dropped it. A
        // challenge or a missing network says nothing about the title.
        if (!isCloudflareError(message) && !await _noNetwork()) {
          await resolver.forget(event.provider!, event.contentUrl);
        }
        send(DetailError(message, provider: via.providerId));
    }
  }
}

/// A catalogue's record, as a page that plays from whichever source is found.
class _Record {
  const _Record(this.page, {this.names = const []});

  final DetailEntity Function(CatalogueLink? via) page;

  /// Every name the catalogue has for the title.
  final List<String> names;

  /// What a source is searched by.
  MovieEntity get hint {
    final own = page(null);
    return MovieEntity(
      externalId: own.contentId,
      title: own.title,
      description: '',
      slug: '',
      url: own.contentUrl,
      provider: own.provider,
      thumbnail: own.thumbnail,
      year: own.year,
      rating: null,
      qualities: null,
      category: '',
      altTitles: [
        for (final name in names)
          if (name != own.title) name,
      ],
    );
  }
}
