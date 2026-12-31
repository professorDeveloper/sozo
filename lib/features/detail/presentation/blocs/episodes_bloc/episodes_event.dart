part of 'episodes_bloc.dart';

abstract class EpisodesEvent {
  const EpisodesEvent();
}

class EpisodesLoad extends EpisodesEvent {
  final String contentUrl;
  final String? provider;

  /// Whatever is held did not do.
  final bool again;
  const EpisodesLoad(this.contentUrl, {this.provider, this.again = false});
}

/// Fetches the list a tap will ask for, saying nothing until it is here.
class EpisodesPrepare extends EpisodesEvent {
  final String contentUrl;
  final String? provider;

  /// Even when one is held: the page was refreshed.
  final bool again;

  /// Past what the source's host remembers, too.
  final bool fresh;
  const EpisodesPrepare(
    this.contentUrl, {
    this.provider,
    this.again = false,
    this.fresh = false,
  });
}

class EpisodesReset extends EpisodesEvent {
  const EpisodesReset();
}
