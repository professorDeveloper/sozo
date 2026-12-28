part of 'detail_bloc.dart';

abstract class DetailEvent {
  const DetailEvent();
}

class DetailLoad extends DetailEvent {
  final String contentUrl;
  final String? provider;

  /// What the card already knew — title, year, category. A catalogue title is
  /// resolved to a source by searching for its name, and the name lives here.
  final MovieEntity? hint;

  /// A reload of a page that is already on screen — pull to refresh. The same
  /// work as a first load, but without the [DetailLoading] that precedes it:
  /// emitting that would tear the title, the poster and the episode list down
  /// to a skeleton and scroll the reader back to the top, which is not what
  /// pulling a page down asks for. The refresh indicator is the progress.
  final bool silent;
  const DetailLoad(
    this.contentUrl, {
    this.provider,
    this.hint,
    this.silent = false,
  });
}
