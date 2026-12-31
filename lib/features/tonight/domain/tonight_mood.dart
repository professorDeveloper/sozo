import 'package:soplay/core/text/search_fold.dart';

/// What somebody is in the mood for. Each stands for the genres sources file
/// such titles under, in the languages the sources are written in.
enum TonightMood {
  funny([
    'comedy',
    'comedia',
    'komediya',
    'comediy',
    'komedija',
    'комедия',
    'komedi',
    'parody',
    'parodiya',
    'пародия',
  ]),
  action([
    'action',
    'accion',
    'jangari',
    'boevik',
    'боевик',
    'экшен',
    'ekshen',
    'aksiyon',
    'adventure',
    'aventura',
    'sarguzasht',
    'priklyucheniya',
    'prikljuchenija',
    'приключения',
    'martial arts',
    'boevieiskusstva',
    'боевые искусства',
    'war',
    'voennyy',
    'военный',
  ]),
  tense([
    'thriller',
    'triller',
    'триллер',
    'suspense',
    'suspenso',
    'crime',
    'crimen',
    'kriminal',
    'criminal',
    'krimi',
    'криминал',
    'jinoyat',
    'mystery',
    'misterio',
    'detektiv',
    'detectiv',
    'детектив',
    'psychological',
  ]),
  romantic([
    'romance',
    'romantika',
    'романтика',
    'romantik',
    'melodrama',
    'мелодрама',
  ]),
  scary([
    'horror',
    'ujas',
    'ujasi',
    'uzhasy',
    'ужасы',
    'qorqinchli',
    'terror',
    'korku',
  ]),
  family([
    'family',
    'familia',
    'oilaviy',
    'semeynyy',
    'семейный',
    'aile',
    'animation',
    'animacion',
    'multfilm',
    'multfilmlar',
    'мультфильм',
    'мультфильмы',
    'kids',
    'children',
    'infantil',
    'bolalar',
    'dlyadetey',
    'детский',
    'сказка',
  ]),
  wonder([
    'fantasy',
    'fantasia',
    'fentezi',
    'fjentezi',
    'фэнтези',
    'fantaziya',
    'sci fi',
    'science fiction',
    'ciencia ficcion',
    'fantastika',
    'fantastic',
    'фантастика',
    'ilmiy fantastika',
    'supernatural',
    'сверхъестественное',
  ]),
  heartfelt([
    'drama',
    'драма',
    'slice of life',
    'povsednevnost',
    'повседневность',
  ]),
  real([
    'documentary',
    'documental',
    'hujjatli',
    'hujjatli film',
    'dokumentalnyy',
    'документальный',
    'biography',
    'biografiya',
    'biografy',
    'biografik',
    'биография',
    'history',
    'historia',
    'tarixiy',
    'istoria',
    'история',
    'historical',
  ]);

  const TonightMood(this.genres);

  final List<String> genres;

  /// Offered at once: the row is a light question, not a genre list.
  static const int most = 7;

  String get labelKey => 'tonight.mood_$name';

  bool matches(Iterable<String> genres) => _names(genres, _folded[this]!);

  static TonightMood? fromName(String? name) {
    for (final mood in values) {
      if (mood.name == name) return mood;
    }
    return null;
  }

  /// The moods a source with these [genres] can answer.
  static List<TonightMood> among(Iterable<String> genres) => [
    for (final mood in values)
      if (mood.matches(genres)) mood,
  ].take(most).toList();

  static final Map<TonightMood, List<String>> _folded = {
    for (final mood in values) mood: _fold(mood.genres),
  };
}

bool isAdultGenre(Iterable<String> genres) => _names(genres, _adult);

/// Narrower than [TonightMood.family]: "Animation" alone is also where sources
/// file cartoons for grown-ups.
bool isKidsGenre(Iterable<String> genres) => _names(genres, _kids);

bool _names(Iterable<String> genres, List<String> aliases) => genres.any((g) {
  final name = ' ${searchFold(g)} ';
  return aliases.any((alias) => name.contains(' $alias '));
});

List<String> _fold(List<String> words) => [
  for (final w in words) searchFold(w),
];

final List<String> _adult = _fold(const [
  'hentai',
  'ecchi',
  'этти',
  'erotica',
  'erotic',
  'erotika',
  'эротика',
  'adult',
  'adults',
  'xxx',
  'porn',
  '18',
]);
final List<String> _kids = _fold(const [
  'family',
  'familia',
  'oilaviy',
  'semeynyy',
  'семейный',
  'aile',
  'kids',
  'children',
  'infantil',
  'bolalar',
  'dlyadetey',
  'детский',
  'сказка',
  'multfilm',
  'multfilmlar',
  'мультфильм',
  'мультфильмы',
]);
