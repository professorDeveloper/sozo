import 'package:soplay/core/text/search_fold.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';

enum TonightKind {
  film,
  series;

  static TonightKind? fromName(String? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }

  /// What a source's own word for a title, or for the row it stands in, says.
  /// Null when it says neither, or both.
  static TonightKind? of(String words) {
    final text = ' ${searchFold(words)}';
    final film = _film.any(text.contains);
    final series = _series.any(text.contains);
    if (text.trim() == 'tv movie') return TonightKind.film;
    return film == series
        ? null
        : (film ? TonightKind.film : TonightKind.series);
  }

  static const _film = [' movie', ' film', ' kino', ' фильм', ' pelicula'];
  static const _series = [
    ' tv',
    ' serie',
    ' serial',
    ' сериал',
    ' show',
    ' dizi',
  ];
}

/// Why a title is suggested, and with it where it came from.
sealed class TonightReason {
  const TonightReason();

  /// Chosen by the person, rather than found at the source.
  bool get isOwn;
}

/// Left in the middle.
class StoppedReason extends TonightReason {
  const StoppedReason(this.entry);

  final ContinueEntry entry;

  @override
  bool get isOwn => true;
}

/// In My List. [since] only when it has been there long enough to be worth
/// saying.
class SavedReason extends TonightReason {
  const SavedReason({this.since});

  final DateTime? since;

  @override
  bool get isOwn => true;
}

class WatchLaterReason extends TonightReason {
  const WatchLaterReason();

  @override
  bool get isOwn => true;
}

/// The source calls it related to [title], which was watched to the end.
class LikeReason extends TonightReason {
  const LikeReason(this.title);

  final String title;

  @override
  bool get isOwn => true;
}

class OnDeviceReason extends TonightReason {
  const OnDeviceReason();

  @override
  bool get isOwn => true;
}

/// From a genre page of the source.
class GenreReason extends TonightReason {
  const GenreReason(this.genre);

  final String genre;

  @override
  bool get isOwn => false;
}

/// From one of the source's rows on Home.
class RailReason extends TonightReason {
  const RailReason(this.rail);

  final String rail;

  @override
  bool get isOwn => false;
}

class TonightCandidate {
  const TonightCandidate({
    required this.movie,
    required this.reason,
    this.kind,
    this.genres,
    this.adult = false,
    this.onDevice = false,
    this.alsoAt = const {},
  });

  final MovieEntity movie;
  final TonightReason reason;

  /// Null when nothing says which.
  final TonightKind? kind;

  /// The genres known so far, null when none are.
  final Set<String>? genres;

  /// From a source for adults, or one nothing is known about.
  final bool adult;

  /// Plays without the internet.
  final bool onDevice;

  /// Other addresses of the same title: a catalogue title is watched and
  /// saved under the source found for it.
  final Set<String> alsoAt;

  bool get wellRated => (movie.rating ?? 0) >= 7.5;

  Set<String> get urls => {movie.url, ...alsoAt}..remove('');

  Set<String> get names => {
    tonightName(movie.title),
    for (final title in movie.altTitles) tonightName(title),
  }..remove('');

  /// What it is remembered by once passed.
  String get key {
    final name = tonightName(movie.title);
    return name.isEmpty ? movie.url : name;
  }

  TonightCandidate copyWith({
    MovieEntity? movie,
    TonightKind? kind,
    Set<String>? genres,
    bool? adult,
    bool? onDevice,
    Set<String>? alsoAt,
  }) => TonightCandidate(
    movie: movie ?? this.movie,
    reason: reason,
    kind: kind ?? this.kind,
    genres: genres ?? this.genres,
    adult: adult ?? this.adult,
    onDevice: onDevice ?? this.onDevice,
    alsoAt: alsoAt ?? this.alsoAt,
  );

  /// The same title as [other] tells it, for what this one does not know.
  ///
  /// Years and scores only from the same page or the same source: another
  /// source's title of this name can be another film.
  TonightCandidate filledFrom(TonightCandidate other) {
    final same =
        urls.any(other.urls.contains) || movie.provider == other.movie.provider;
    final genres = {...?this.genres, ...?other.genres};
    return copyWith(
      movie: same ? filledMovie(movie, other.movie) : null,
      kind: kind ?? (same ? other.kind : null),
      genres: genres.isEmpty ? null : genres,
      adult: adult || other.adult,
      onDevice: onDevice || (other.onDevice && urls.any(other.urls.contains)),
      alsoAt: same ? {...alsoAt, ...other.urls} : null,
    );
  }
}

/// [movie] with what it lacks taken from [other].
MovieEntity filledMovie(MovieEntity movie, MovieEntity other) => MovieEntity(
  externalId: movie.externalId.isEmpty ? other.externalId : movie.externalId,
  title: movie.title.trim().isEmpty ? other.title : movie.title,
  description: movie.description.trim().isEmpty
      ? other.description
      : movie.description,
  slug: movie.slug.isEmpty ? other.slug : movie.slug,
  url: movie.url,
  provider: movie.provider,
  thumbnail: _textOr(movie.thumbnail, other.thumbnail),
  banner: _textOr(movie.banner, other.banner),
  year: (movie.year ?? 0) > 0 ? movie.year : other.year,
  rating: (movie.rating ?? 0) > 0 ? movie.rating : other.rating,
  qualities: movie.qualities ?? other.qualities,
  category: movie.category.isEmpty ? other.category : movie.category,
  altTitles: movie.altTitles.isEmpty ? other.altTitles : movie.altTitles,
);

String? _textOr(String? text, String? other) =>
    text == null || text.isEmpty ? other : text;

/// A title's name to compare by: "Дюна (2021)" and "дюна" are one.
String tonightName(String title) =>
    searchFold(title.replaceFirst(_yearAtEnd, ''));

final RegExp _yearAtEnd = RegExp(r'\s*[(\[]\d{4}[)\]]\s*$');
