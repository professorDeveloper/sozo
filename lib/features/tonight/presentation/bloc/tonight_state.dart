import 'package:equatable/equatable.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/domain/tonight_mood.dart';

/// The one line the page may say about where the titles come from.
enum TonightNote { offline, looking, noAnswer }

class TonightState extends Equatable {
  const TonightState({
    this.cards = const [],
    this.index = 0,
    this.deck = 0,
    this.moods = const [],
    this.mood,
    this.kind,
    this.showsKinds = false,
    this.asking = false,
    this.offline = false,
    this.failed = false,
    this.canStartOver = false,
    this.sourceName = '',
  });

  /// The titles already passed, the one on screen at [index], and the ones
  /// after it. [index] is past the end once they ran out.
  final List<TonightCandidate> cards;
  final int index;

  /// Counts up each time the titles are dealt anew.
  final int deck;

  final List<TonightMood> moods;
  final TonightMood? mood;
  final TonightKind? kind;

  /// Whether films and series can be told apart here.
  final bool showsKinds;

  /// The source is still being asked.
  final bool asking;
  final bool offline;
  final bool failed;

  /// Something was passed this evening.
  final bool canStartOver;
  final String sourceName;

  TonightCandidate? get current => index < cards.length ? cards[index] : null;

  bool get isOver => current == null && !asking;

  TonightNote? get note {
    if (offline) return TonightNote.offline;
    final title = current;
    final fits =
        mood == null || (title != null && mood!.matches(title.genres ?? {}));
    if (asking) return fits ? null : TonightNote.looking;
    if (!failed) return null;
    return fits && cards.skip(index).any((c) => !c.reason.isOwn)
        ? null
        : TonightNote.noAnswer;
  }

  TonightState copyWith({
    List<TonightCandidate>? cards,
    int? index,
    int? deck,
    List<TonightMood>? moods,
    bool? showsKinds,
    bool? asking,
    bool? offline,
    bool? failed,
    bool? canStartOver,
  }) => TonightState(
    cards: cards ?? this.cards,
    index: index ?? this.index,
    deck: deck ?? this.deck,
    moods: moods ?? this.moods,
    mood: mood,
    kind: kind,
    showsKinds: showsKinds ?? this.showsKinds,
    asking: asking ?? this.asking,
    offline: offline ?? this.offline,
    failed: failed ?? this.failed,
    canStartOver: canStartOver ?? this.canStartOver,
    sourceName: sourceName,
  );

  @override
  List<Object?> get props => [
    cards,
    index,
    deck,
    moods,
    mood,
    kind,
    showsKinds,
    asking,
    offline,
    failed,
    canStartOver,
    sourceName,
  ];
}
