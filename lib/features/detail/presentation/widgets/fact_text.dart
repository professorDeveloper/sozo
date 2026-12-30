import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';

import 'package:soplay/core/system/app_dates.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/domain/entities/record_info.dart';
import 'package:soplay/features/detail/domain/genre_page.dart';

/// The facts of a title in the viewer's language.
///
/// The catalogues write in English and in codes; what is not known here is
/// shown the way it came.
String factText(BuildContext context, RecordFact fact) {
  final raw = fact.raw;
  return switch (fact.labelKey) {
        'detail.about_format' when raw is String => titleFormatText(raw),
        'detail.about_source' when raw is String => _keyed(_sources, raw),
        'detail.about_status' when raw is String => _keyed(_statuses, raw),
        'detail.about_budget' || 'detail.about_box_office' when raw is num =>
          NumberFormat.compactSimpleCurrency(
            locale: _numberLocale(context),
            name: 'USD',
          ).format(raw),
        'detail.about_rank' when raw is AnilistRank => _rankText(context, raw),
        _ when raw is num => _number(context, raw),
        _ => null,
      } ??
      fact.value;
}

/// TV, MOVIE, ONE_SHOT… as a word.
String titleFormatText(String code) =>
    _keyed(_formats, code) ?? code.replaceAll('_', ' ');

/// "24 min" in the viewer's words. Any other wording is a source's own.
String durationText(String duration) {
  final minutes = RegExp(r'^(\d+)\s*min$').firstMatch(duration.trim());
  return minutes == null
      ? duration.trim()
      : 'notifications.time_minutes'.tr(args: [minutes.group(1)!]);
}

/// A genre as AniList or TMDB names it, "Action & Adventure" included. A
/// source's own word stays.
String genreText(String genre) {
  final parts = genre.trim().split(' & ');
  final names = [for (final p in parts) _genre(p.trim())];
  return names.contains(null) ? genre.trim() : names.join(' & ');
}

String? _genre(String name) {
  final slug = name == 'Science Fiction' ? 'sci-fi' : genreSlug(name);
  final key = 'onboarding.genre_names.$slug';
  final text = key.tr();
  return text == key ? null : text;
}

/// The day an episode came out. Anything but a date is a source's own words.
String airDateText(BuildContext context, String airdate) {
  final day = DateTime.tryParse(airdate.trim());
  return day == null
      ? airdate.trim()
      : AppDates.format(
          day,
          locale: Localizations.localeOf(context).toString(),
          pattern: AppDates.pattern,
        );
}

/// A country as TMDB or AniList names it. A source's own spelling stays.
String countryText(String country) {
  final name = country.trim();
  final code = _countries[name] ?? name;
  return _countries.containsValue(code)
      ? 'detail.country_${code.toLowerCase()}'.tr()
      : name;
}

String? _keyed(Map<String, String> keys, String raw) =>
    keys[raw.toUpperCase().replaceAll(' ', '_')]?.tr();

String _number(BuildContext context, num value) =>
    NumberFormat.decimalPattern(_numberLocale(context)).format(value);

/// `intl` has no numbers for Cantonese and for both Kurdish languages.
String _numberLocale(BuildContext context) {
  final locale = Localizations.localeOf(context);
  if (NumberFormat.localeExists(locale.toString())) return locale.toString();
  return locale.languageCode == 'yue' ? 'zh_HK' : 'en';
}

String _rankText(BuildContext context, AnilistRank rank) {
  final place = _number(context, rank.rank);
  final season = _seasons[rank.season];
  return [
    (rank.popular ? 'detail.rank_popular' : 'detail.rank_rated').tr(
      args: [place],
    ),
    if (season == null)
      'trivia.scope_all_time'.tr()
    else
      [season.tr(), ?rank.year].join(' '),
  ].join(' · ');
}

const _formats = {
  'TV': 'detail.format_tv',
  'TV_SHORT': 'detail.format_tv_short',
  'MOVIE': 'trakt.movie',
  'SPECIAL': 'search.discovery.special',
  'MUSIC': 'search.discovery.music',
  'MANGA': 'ext.type_manga',
  'NOVEL': 'detail.format_light_novel',
  'ONE_SHOT': 'detail.format_one_shot',
};

const _sources = {
  'ORIGINAL': 'detail.source_original',
  'MANGA': 'ext.type_manga',
  'ANIME': 'ext.type_anime',
  'NOVEL': 'ext.type_novel',
  'LIGHT_NOVEL': 'detail.format_light_novel',
  'WEB_NOVEL': 'detail.source_web_novel',
  'VISUAL_NOVEL': 'detail.source_visual_novel',
  'VIDEO_GAME': 'detail.source_video_game',
  'GAME': 'detail.source_game',
  'COMIC': 'detail.source_comic',
  'PICTURE_BOOK': 'detail.source_picture_book',
  'LIVE_ACTION': 'detail.source_live_action',
  'MULTIMEDIA_PROJECT': 'detail.source_multimedia',
  'OTHER': 'detail.source_other',
};

const _statuses = {
  'RELEASING': 'search.discovery.releasing',
  'FINISHED': 'search.discovery.finished',
  'NOT_YET_RELEASED': 'search.discovery.upcoming',
  'HIATUS': 'search.discovery.hiatus',
  'CANCELLED': 'search.discovery.cancelled',
  'CANCELED': 'search.discovery.cancelled',
  'ENDED': 'search.discovery.finished',
  'RETURNING_SERIES': 'detail.status_returning',
  'RELEASED': 'detail.status_released',
  'PLANNED': 'detail.status_planned',
  'IN_PRODUCTION': 'detail.status_in_production',
  'POST_PRODUCTION': 'detail.status_post_production',
  'RUMORED': 'detail.status_rumored',
  'PILOT': 'detail.status_pilot',
};

const _seasons = {
  'WINTER': 'search.discovery.winter',
  'SPRING': 'search.discovery.spring',
  'SUMMER': 'search.discovery.summer',
  'FALL': 'search.discovery.fall',
};

/// TMDB's English names, by the code the translations are kept under.
const _countries = {
  'Japan': 'JP',
  'South Korea': 'KR',
  'China': 'CN',
  'Taiwan': 'TW',
  'Hong Kong': 'HK',
  'United States of America': 'US',
  'United States': 'US',
  'United Kingdom': 'GB',
  'France': 'FR',
  'Germany': 'DE',
  'Italy': 'IT',
  'Spain': 'ES',
  'Canada': 'CA',
  'Australia': 'AU',
  'India': 'IN',
  'Russia': 'RU',
  'Soviet Union': 'SU',
  'Turkey': 'TR',
  'Uzbekistan': 'UZ',
  'Kazakhstan': 'KZ',
  'Kyrgyz Republic': 'KG',
  'Tajikistan': 'TJ',
  'Turkmenistan': 'TM',
  'Azerbaijan': 'AZ',
  'Armenia': 'AM',
  'Georgia': 'GE',
  'Belarus': 'BY',
  'Ukraine': 'UA',
  'Brazil': 'BR',
  'Mexico': 'MX',
  'Argentina': 'AR',
  'Colombia': 'CO',
  'Chile': 'CL',
  'Thailand': 'TH',
  'Philippines': 'PH',
  'Indonesia': 'ID',
  'Vietnam': 'VN',
  'Malaysia': 'MY',
  'Singapore': 'SG',
  'Sweden': 'SE',
  'Denmark': 'DK',
  'Norway': 'NO',
  'Finland': 'FI',
  'Iceland': 'IS',
  'Belgium': 'BE',
  'Netherlands': 'NL',
  'Ireland': 'IE',
  'New Zealand': 'NZ',
  'Poland': 'PL',
  'Czech Republic': 'CZ',
  'Hungary': 'HU',
  'Romania': 'RO',
  'Austria': 'AT',
  'Switzerland': 'CH',
  'Portugal': 'PT',
  'Greece': 'GR',
  'Iran': 'IR',
  'Egypt': 'EG',
  'Israel': 'IL',
  'Saudi Arabia': 'SA',
  'United Arab Emirates': 'AE',
  'Pakistan': 'PK',
  'Nigeria': 'NG',
  'South Africa': 'ZA',
};
