/// How long a film is, from the text its source gives: "2h 28m", "148 min",
/// "1 soat 45 daqiqa", "02:28:00". Null for anything less plain, a bare number
/// included: nobody says what it counts.
Duration? filmLength(String text) {
  final value = text.trim().toLowerCase();
  final match = _clock.firstMatch(value) ?? _words.firstMatch(value);
  if (match == null) return null;
  final length = Duration(
    hours: int.parse(match.namedGroup('h') ?? '0'),
    minutes: int.parse(match.namedGroup('m') ?? '0'),
  );
  return length > Duration.zero && length <= const Duration(hours: 12)
      ? length
      : null;
}

final RegExp _clock = RegExp(r'^(?<h>\d{1,2}):(?<m>[0-5]\d)(?::[0-5]\d)?$');

final RegExp _words = RegExp(
  r'^(?:(?<h>\d{1,2})\s*'
  r'(?:hours?|hrs?|h|horas?|heures?|stunden?|std|soat|saat|sa|часа|часов|час|ч)'
  r'\.?)?[\s,]*'
  r'(?:(?<m>\d{1,3})\s*'
  r'(?:minutes?|mins?|m|minutos?|minuten|minut|daqiqa|daq|dakika|dk'
  r'|минуты|минута|минут|мин|м)\.?)?$',
);
