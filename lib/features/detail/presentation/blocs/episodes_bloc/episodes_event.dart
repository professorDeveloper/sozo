part of 'episodes_bloc.dart';

abstract class EpisodesEvent {
  const EpisodesEvent();
}

class EpisodesLoad extends EpisodesEvent {
  final String contentUrl;
  final String? provider;
  const EpisodesLoad(this.contentUrl, {this.provider});
}

/// Fetches the list a tap will ask for, saying nothing until it is here.
class EpisodesPrepare extends EpisodesEvent {
  final String contentUrl;
  final String? provider;

  /// Even when one is held: the page was refreshed.
  final bool again;
  const EpisodesPrepare(this.contentUrl, {this.provider, this.again = false});
}

class EpisodesReset extends EpisodesEvent {
  const EpisodesReset();
}
