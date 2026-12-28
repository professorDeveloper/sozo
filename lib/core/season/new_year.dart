/// When the New Year touches are on. They end by themselves.
abstract final class NewYear {
  static bool inSeason(DateTime now) =>
      (now.month == 12 && now.day >= 20) || (now.month == 1 && now.day <= 10);

  /// The year the night of 31 December brings in, or null on any other night.
  static int? nightOf(DateTime now) {
    if (now.month == 12 && now.day == 31 && now.hour >= 18) return now.year + 1;
    if (now.month == 1 && now.day == 1 && now.hour < 6) return now.year;
    return null;
  }
}
