import 'package:soplay/features/archive/domain/archive_item.dart';
import 'package:soplay/features/archive/domain/archive_text.dart';

/// Which uploads Sozo shows.
///
/// Anybody can upload to the Archive and pick a licence for it, so the licence
/// alone proves nothing: thousands of studio films there say "public domain".
/// An upload has to pass on facts its uploader does not control as well — a
/// curated collection, the film's age, and the date the Archive took it in.
/// Up to 2012 the films in these collections were the well-known ones whose
/// United States copyright was never renewed; the false claims came later.
///
/// [query] asks the Archive for such items and [allows] checks each one again,
/// in lists and for a title opened by its address alike.
class ArchiveRights {
  ArchiveRights({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  static const Set<String> collections = {
    'feature_films',
    'prelinger',
    'universal_newsreels',
    'classic_cartoons',
    'vintage_cartoons',
    'more_animation',
    'open-film-trust',
  };

  /// Newer than the rest of the rule allows, each checked by hand: released by
  /// its makers under a free licence, or published without a copyright notice
  /// when United States law still asked for one.
  static const Set<String> checkedByHand = {
    'BigBuckBunny_124',
    'ElephantsDream',
    'Sintel',
    'Tears-of-Steel',
    'CosmosLaundromatFirstCycle',
    'sprite-fright',
    'wing_it',
    'Sita_Sings_the_Blues',
    'night_of_the_living_dead_dvd',
    'ManosTheHandsofFate',
  };

  /// A film from after this year kept its copyright without any renewal.
  static const int lastRenewalYear = 1963;

  static const int lastUploadYear = 2012;

  /// United States copyright runs for 95 years after the year of publication.
  int get lastFreeYear => _now().year - 96;

  static bool _isPublicDomain(String licence) =>
      licence.contains('publicdomain');

  /// Not the non-commercial ones: the app cannot promise to be that.
  static bool _isCreativeCommons(String licence) =>
      licence.contains('creativecommons.org/licenses/') &&
      !licence.contains('-nc');

  /// [listed] is for an answer to [query], which leaves the collections out:
  /// with everybody's favourites in it, that field alone is most of a page.
  bool allows(ArchiveItem item, {bool listed = false}) {
    if (item.identifier.isEmpty || item.isRestricted) return false;
    if (!listed) {
      if (item.mediatype != 'movies') return false;
      if (!item.collections.any(collections.contains)) return false;
    }
    final licence = item.licence;
    final public = _isPublicDomain(licence);
    if (!public && !_isCreativeCommons(licence)) return false;
    if (checkedByHand.contains(item.identifier)) return true;

    final year = item.latestYear;
    final uploaded = item.uploadedAt;
    if (year == null || uploaded == null) return false;
    if (uploaded.year > lastUploadYear) return false;
    if (year > lastFreeYear && (year > lastRenewalYear || !public)) {
      return false;
    }
    return !_isUnsuitable(item, year);
  }

  /// [within] narrows the answer to a shelf or to the words of a search.
  String query([String? within]) {
    final rule =
        'publicdate:[1996-01-01 TO $lastUploadYear-12-31] '
        'AND NOT licenseurl:*by-nc* '
        'AND ((year:[1870 TO $lastFreeYear] '
        'AND licenseurl:(*publicdomain* OR *creativecommons*)) '
        'OR (year:[${lastFreeYear + 1} TO $lastRenewalYear] '
        'AND licenseurl:*publicdomain*)) '
        'AND collection:(${_anyOf(collections)}) '
        'AND NOT access-restricted-item:true';
    return [
      'mediatype:movies',
      // Without an MP4 there is nothing the app could play.
      'format:(*MPEG4* OR *264*)',
      '(($rule) OR identifier:(${_anyOf(checkedByHand)}))',
      if (within != null) '($within)',
    ].join(' AND ');
  }

  static String _anyOf(Iterable<String> values) =>
      values.map((v) => '"$v"').join(' OR ');

  static final RegExp _adult = RegExp(
    r'\b(?:sex\w*|\w*sploitation|nud(?:e|es|ity|ism|ists?)|erotic\w*|porn\w*|'
    r'striptease|strippers?|stag\s+(?:films?|reels?)|topless|girlie|xxx|'
    r'adults?\s+only|japs?|nigger\w*|darkies?|pickaninn\w+|blackface)\b',
    caseSensitive: false,
  );

  /// Machine colour and upscaling is somebody's new work on an old film.
  static final RegExp _reworked = RegExp(
    r'\b(?:colou?ri[sz]ed|de-?oldify|ai[\s-]+(?:enhanced|upscaled|colou?r\w*))\b',
    caseSensitive: false,
  );

  bool _isUnsuitable(ArchiveItem item, int year) {
    final words = '${item.rawTitle} | ${item.subjects.join(' | ')}';
    if (_adult.hasMatch(words) || _reworked.hasMatch(words)) return true;
    final title = ArchiveText.key(item.title);
    return _named(title, _unsuitable) ||
        year > lastFreeYear && _named(title, _claimed);
  }

  static bool _named(String title, Set<String> names) {
    if (names.contains(title)) return true;
    // Some titles are a file name with no spaces left in it.
    if (names.any((n) => ArchiveText.sameName(n, title))) return true;
    final words = title.split(' ');
    for (var n = 2; n < words.length; n++) {
      if (names.contains(words.take(n).join(' '))) return true;
    }
    return false;
  }

  /// Exploitation films, real deaths and racist caricature, by
  /// [ArchiveText.key]. A name of two words or more also matches at the start
  /// of a longer title.
  static const Set<String> _unsuitable = {
    'argentine admitted to world parley',
    'auschwitz',
    'auschwitz oświęcim',
    'beaten nazis sign historic surrender',
    'betty boop bamboo isle',
    'betty boop ill be glad when youre dead',
    'big three confer',
    'birth of a nation',
    'blonde captive',
    'blonde in bondage',
    'boys beware',
    'chained for life',
    'child bride',
    'cocaine fiends',
    'confessions of a vice baron',
    'congolaise',
    'dance hall racket',
    'diary of a nudist',
    'experiments in the revival of organisms',
    'extra scoop first actual pictures assassination',
    'five minutes to love',
    'gambling with souls',
    'here is germany',
    'hon dansade en sommar',
    'horrors of spider island',
    'house on bare mountain',
    'japoteurs',
    'jungle jitters',
    'kid in africa',
    'kid n africa',
    'kidnappers lynched',
    'lest we forget',
    'liane das madchen',
    'mad youth',
    'maniac',
    'manila free of japanese domination',
    'marihuana',
    'minstrel man',
    'molotov here for security conference',
    'mr hook tokyo woes',
    'mussolini executed',
    'my japan',
    'naked youth',
    'nazi concentration camps',
    'nazi murder mills',
    'nazi plan',
    'one summer of happiness',
    'plane dumb',
    'plantation act',
    'polly tix in washington',
    'rally for castro',
    'reefer madness',
    'scrub me mama',
    'she shoulda said no',
    'slaves in bondage',
    'take heed mr tojo',
    'teaserama',
    'teenage devil dolls',
    'test tube babies',
    'triumph of the will',
    'violent years',
    'war babies',
    'what becomes of the children',
    'women in the night',
  };

  /// In the collections and marked public domain, yet doubtful: mostly British,
  /// Chinese, Italian and Soviet films, whose United States copyright came back
  /// in 1996 if it still ran at home, and a few from studios that renewed.
  static const Set<String> _claimed = {
    '39 steps',
    'adventures of don quixote',
    'adventures of tartu',
    'aerograd',
    'aerograd аероград',
    'alfs button afloat',
    'amazing adventure',
    'as you like it',
    'assignment outer space',
    'atom age vampire',
    'attack from space',
    'avenging hand',
    'back room boy',
    'baltiytsi',
    'baltiytsi балтийцы',
    'beachcomber',
    'bees in paradise',
    'big fella',
    'big road',
    'black tights',
    'bloody brood',
    'bush pilot',
    'case of the frightened lady',
    'catherine the great',
    'city of the dead',
    'clairvoyant',
    'close call for boston blackie',
    'clouds over europe',
    'colossus and the amazon queen',
    'conceited general',
    'crossroads 十字街頭',
    'dark journey',
    'dark tower',
    'del odio nace el amor',
    'desert victory',
    'devils caveliers',
    'die verkaufte braut',
    'divorce of lady x',
    'elephant boy',
    'evil mind',
    'face at the window',
    'first of the few',
    'first spaceship on venus',
    'frank sinatra timex show',
    'friday the thirteenth',
    'gasbags',
    'ghost train',
    'ghoul',
    'giant of marathon',
    'going spanish',
    'good time girl',
    'great expectations',
    'gumbasia',
    'harvard here i come',
    'hercules and the captive women',
    'hercules unchained',
    'high command',
    'his royal highness',
    'hole',
    'horror hotel',
    'i thank you',
    'in melbourne tonight',
    'in which we serve',
    'inspector hornleigh',
    'its a wonderful life',
    'jamaica inn',
    'johnny o clock',
    'juggernaut',
    'king arthur was a gentleman',
    'lady vanishes',
    'last chance',
    'lieutenant kizhe',
    'life with father',
    'limping man',
    'miss london ltd',
    'murder at the baskervilles',
    'mush and milk',
    'napoleon',
    'niemandsland',
    'niemandsland hell on earth',
    'non stop new york',
    'o kay for sound',
    'oh mr porter',
    'our town',
    'phantom ship',
    'princess iron fan',
    'private life of don juan',
    'private life of henry',
    'pygmalion',
    'q planes',
    'que viva mexico',
    'ramsbottom rides again',
    'range feud',
    'rembrandt',
    'return of the scarlet pimpernel',
    'rise of catherine the great',
    'riverside murder',
    'sabotage',
    'scarlet pimpernel',
    'scrooge',
    'secret agent',
    'seven sinners',
    'sexton blake',
    'shadow',
    'sign of four',
    'silver blaze',
    'snow queen',
    'song at midnight',
    'song of freedom',
    'song of the fishermen',
    'sons of hercules',
    'speckled band',
    'spellbound',
    'spitfire',
    'spring in a small town',
    'spring river flows east',
    'storm in a teacup',
    'stranger in town',
    'street angel',
    'sword of lancelot',
    'teenage thunder',
    'there goes the bride',
    'things happen at night',
    'things to come',
    'this life of mine',
    'three songs of lenin',
    'thunder in the city',
    'torch',
    'transatlantic tunnel',
    'triumph of sherlock holmes',
    'two fisted law',
    'waltzes from vienna',
    'warning from space',
    'waves washing the sand',
    'we dive at dawn',
    'werewolf in a girls dormitory',
    'what price vengeance',
    'white haired girl',
    'white warrior',
    'young and innocent',
  };
}
