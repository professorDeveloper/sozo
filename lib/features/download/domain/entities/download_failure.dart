/// Why a download stopped, as a value rather than a sentence.
///
/// The old code stored nothing at all: a failed row said "Failed" and that was
/// the whole story, so "the disk is full", "the link expired" and "there is no
/// network" were one indistinguishable state with one useless retry button.
///
/// Classification is pure and testable; the wording lives in the widget layer,
/// which is where localisation belongs. There is a test that keeps this file
/// free of Flutter.
enum DownloadFailureKind {
  /// No connection, a timeout, a dropped socket. Retrying is the right move.
  network('network', retryable: true),

  /// The host refused: 401/403, or a token that has expired. The link has to
  /// be resolved again (see `DownloadItem.needsNewLink`), which means playing
  /// the title once when the row does not know how.
  refused('refused', retryable: false),

  /// 404 / 410 — the file has moved or gone.
  gone('gone', retryable: false),

  /// Not enough room on the device.
  noSpace('no_space', retryable: true),

  /// The server answered, but with something that is not media — an HTML
  /// error page or a challenge served as 200. Saving it produces a file that
  /// completes and then fails to open, which is the worst shape a failure can
  /// take.
  notMedia('not_media', retryable: false),

  /// The transfer finished but the artefact did not survive verification:
  /// missing segments, a zero-length file, a truncated part.
  incomplete('incomplete', retryable: true),

  /// Anything else. The raw message is kept and shown.
  unknown('unknown', retryable: true);

  const DownloadFailureKind(this.id, {required this.retryable});

  /// Persisted. Never rename one.
  final String id;

  /// Whether trying the same thing again can plausibly work.
  final bool retryable;

  /// What a link that has expired is answered with: a refusal, nothing, or
  /// the site's own page.
  bool get linkIsDead =>
      this == DownloadFailureKind.refused ||
      this == DownloadFailureKind.gone ||
      this == DownloadFailureKind.notMedia;

  String get messageKey => 'downloads.error.$id';

  static DownloadFailureKind fromId(String? id) {
    for (final k in DownloadFailureKind.values) {
      if (k.id == id) return k;
    }
    return DownloadFailureKind.unknown;
  }

  /// What went wrong, from whatever the transfer layer said.
  ///
  /// The substrings are the ones the two engines actually produce — Dio's
  /// exception text on the Dart path, `HttpURLConnection`'s on the Android
  /// one — so a message from either lands in the same bucket.
  static DownloadFailureKind classify(String raw) {
    final l = raw.toLowerCase();
    if (l.isEmpty) return DownloadFailureKind.unknown;
    if (l.contains('enospc') ||
        l.contains('no space') ||
        l.contains('not enough space') ||
        l.contains('disk full')) {
      return DownloadFailureKind.noSpace;
    }
    // Before the statuses: these quote hosts, addresses and ports, which may
    // have a 403 in them. The last four are Android's own words.
    if (l.contains('timeout') ||
        l.contains('timed out') ||
        l.contains('connection') ||
        l.contains('socket') ||
        l.contains('unreachable') ||
        l.contains('network') ||
        l.contains('resolve host') ||
        l.contains('no address associated') ||
        l.contains('failed to connect') ||
        l.contains('end of stream')) {
      return DownloadFailureKind.network;
    }
    if (l.contains('403') || l.contains('401') || l.contains('forbidden')) {
      return DownloadFailureKind.refused;
    }
    if (l.contains('404') || l.contains('410') || l.contains('not found')) {
      return DownloadFailureKind.gone;
    }
    // The engines say "not media" when they mean it. A bare "html" also
    // matched segment urls inside a network error — vidapi's `page-3.html`,
    // anikoto's `seg-2-f1-v1-a1.html` — and labelled a dropped connection
    // "the source sent a web page".
    if (l.startsWith('not media') ||
        l.contains('web page') ||
        l.contains('content-type')) {
      return DownloadFailureKind.notMedia;
    }
    if (l.contains('incomplete') ||
        l.contains('truncated') ||
        l.contains('missing segment') ||
        l.contains('verification')) {
      return DownloadFailureKind.incomplete;
    }
    return DownloadFailureKind.unknown;
  }
}
