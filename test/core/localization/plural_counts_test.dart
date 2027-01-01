import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json(String locale) =>
    jsonDecode(File('assets/translations/$locale.json').readAsStringSync())
        as Map<String, dynamic>;

/// As `main.dart` sets it up.
void _speak(String locale) => Localization.load(
  Locale(locale),
  translations: Translations(_json(locale)),
  fallbackTranslations: Translations(_json('en')),
  ignorePluralRules: false,
);

const _forms = {'zero', 'one', 'two', 'few', 'many', 'other'};

/// `section.key` → its forms, for every text that has more than one.
Map<String, Map<String, String>> _plurals(
  Map<String, dynamic> node, [
  String prefix = '',
]) {
  final out = <String, Map<String, String>>{};
  node.forEach((key, value) {
    if (value is! Map<String, dynamic>) return;
    if (value.keys.every(_forms.contains)) {
      out['$prefix$key'] = value.cast();
    } else {
      out.addAll(_plurals(value, '$prefix$key.'));
    }
  });
  return out;
}

void main() {
  final locales = [
    for (final f in Directory('assets/translations').listSync())
      if (f.path.endsWith('.json'))
        f.uri.pathSegments.last.replaceAll('.json', ''),
  ]..sort();

  tearDown(() => Localization.load(const Locale('en')));

  void says(String locale, String key, Map<int, String> expected) {
    _speak(locale);
    expect({for (final n in expected.keys) n: key.plural(n)}, expected);
  }

  test('English counts one apart from many', () {
    says('en', 'search.results_n', {
      0: '0 results',
      1: '1 result',
      2: '2 results',
      21: '21 results',
    });
    says('en', 'comments.replies', {1: '1 reply', 5: '5 replies'});
    says('en', 'tracker.n_episodes', {1: '1 episode', 12: '12 episodes'});
    says('en', 'streak.current_n_days', {1: '1 day', 2: '2 days'});
  });

  test('Russian has its three endings', () {
    says('ru', 'search.results_n', {
      1: '1 результат',
      2: '2 результата',
      5: '5 результатов',
      11: '11 результатов',
      21: '21 результат',
      112: '112 результатов',
      124: '124 результата',
    });
    says('ru', 'comments.count', {
      1: '1 комментарий',
      3: '3 комментария',
      14: '14 комментариев',
    });
    says('ru', 'tracker.n_episodes', {
      1: '1 серия',
      4: '4 серии',
      24: '24 серии',
      25: '25 серий',
    });
    says('ru', 'streak.current_n_days', {
      1: '1 день',
      22: '22 дня',
      30: '30 дней',
    });
    says('ru', 'achievements.unit_movies', {
      1: '1 фильм',
      2: '2 фильма',
      50: '50 фильмов',
    });
    says('ru', 'downloads.pages_count', {
      1: '1 страница',
      33: '33 страницы',
      40: '40 страниц',
    });
    says('ru', 'outage.body_with_local', {
      1: 'Серверы Sozo недоступны. Ваш 1 локальный источник работает.',
      3: 'Серверы Sozo недоступны. Ваши 3 локальных источника работают.',
    });
  });

  test('Arabic has its six', () {
    says('ar', 'comments.count', {
      0: 'لا تعليقات',
      1: 'تعليق واحد',
      2: 'تعليقان',
      3: '3 تعليقات',
      11: '11 تعليقًا',
      100: '100 تعليق',
      103: '103 تعليقات',
    });
    says('ar', 'streak.current_n_days', {
      1: 'يوم واحد',
      2: 'يومان',
      7: '7 أيام',
      30: '30 يومًا',
      100: '100 يوم',
    });
    says('ar', 'tracker.n_episodes', {
      2: 'حلقتان',
      5: '5 حلقات',
      24: '24 حلقة',
    });
  });

  test('Uzbek does not change the noun', () {
    says('uz', 'search.results_n', {1: '1 ta natija', 21: '21 ta natija'});
    says('uz', 'tracker.n_episodes', {1: '1 qism', 12: '12 qism'});
    says('uz', 'streak.current_n_days', {1: '1 kun', 5: '5 kun'});
  });

  test('a count out of a total agrees with the total', () {
    String of(String locale, int n, int total) {
      _speak(locale);
      return 'detail.episodes_count_of'.plural(total, args: ['$n', '$total']);
    }

    expect(of('en', 3, 12), '3 of 12 episodes');
    expect(of('ru', 3, 12), '3 из 12 эпизодов');
    expect(of('ru', 3, 21), '3 из 21 эпизода');
    expect(of('uz', 3, 12), '3 / 12 qism');
    expect(of('ar', 1, 2), '1 من أصل حلقتين');
    expect(of('ar', 3, 10), '3 من أصل 10 حلقات');
  });

  test('a count with a name keeps the rest of the sentence', () {
    _speak('ru');
    expect(
      'trivia.fans_meta'.plural(2, name: 'rounds', namedArgs: {'fandom': '80'}),
      '2 раунда · 80% средний фандом',
    );
    expect(
      'achievements.streak_to_go'.plural(3, args: ['3', 'Золото']),
      'Ещё 3 дня до уровня «Золото»',
    );
  });

  test('no count anywhere is left with a bare placeholder or a hole', () {
    final english = _plurals(_json('en'));
    final problems = <String>[];
    for (final locale in locales) {
      final own = _plurals(_json(locale));
      english.forEach((key, forms) {
        // A form English has and a language lacks is shown in English.
        final missing = forms.keys.toSet().difference({...?own[key]?.keys});
        if (missing.isNotEmpty) problems.add('$locale $key lacks $missing');
      });
      own.forEach((key, forms) {
        final tokens = RegExp(r'\{[a-z]*\}');
        final expected = tokens.allMatches(forms['other'] ?? '').length;
        forms.forEach((form, text) {
          // Arabic names these numbers in the word itself.
          if (locale == 'ar' && const {'zero', 'one', 'two'}.contains(form)) {
            return;
          }
          if (tokens.allMatches(text).length != expected) {
            problems.add('$locale $key.$form');
          }
        });
      });
    }
    expect(problems, isEmpty);
  });

  test('no screen asks for a count as if it had one form', () {
    final counts = _plurals(_json('en')).keys.toSet();
    final plain = RegExp(r"'([a-z_]+\.[a-z_]+)'\s*\.tr\(");
    final wrong = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          for (final m in plain.allMatches(f.readAsStringSync()))
            if (counts.contains(m[1])) '${f.path}: ${m[1]}',
    ];
    expect(wrong, isEmpty);
  });

  test('the app asks for the plural rules', () {
    // The package leaves them out unless told, and "few" is never said.
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains('ignorePluralRules: false'),
    );
  });
}
