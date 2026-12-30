part of 'comments_bloc.dart';

abstract class CommentsEvent {
  const CommentsEvent();
}

/// Shows a title's threads. Sent again when an address changes or a read
/// failed: what is already on screen is kept, and only the rest is read.
class CommentsInit extends CommentsEvent {
  final String provider;
  final String contentUrl;

  /// Null keeps the title-level thread.
  final String? episodeKey;

  /// Threads shown in the same list. New comments never go to them.
  final List<CommentThread> also;
  const CommentsInit({
    required this.provider,
    required this.contentUrl,
    this.episodeKey,
    this.also = const [],
  });
}

class CommentsRefresh extends CommentsEvent {
  const CommentsRefresh();
}

class CommentsLoadMore extends CommentsEvent {
  const CommentsLoadMore();
}

class CommentsToggleReplies extends CommentsEvent {
  final String commentId;
  const CommentsToggleReplies(this.commentId);
}

class CommentsLoadReplies extends CommentsEvent {
  final String commentId;
  const CommentsLoadReplies(this.commentId);
}

class CommentsCreate extends CommentsEvent {
  final String text;

  /// The comment this replies to, whose thread the reply goes to.
  final CommentEntity? parent;
  final bool spoiler;
  final int? atSec;
  const CommentsCreate({
    required this.text,
    this.parent,
    this.spoiler = false,
    this.atSec,
  });

  String? get parentId => parent?.id;
}

class CommentsEdit extends CommentsEvent {
  final String id;
  final String text;

  /// Null leaves the flag as it was.
  final bool? spoiler;
  const CommentsEdit({required this.id, required this.text, this.spoiler});
}

class CommentsDelete extends CommentsEvent {
  final String id;
  const CommentsDelete(this.id);
}

/// The viewer blocked [userId]. The server leaves that person out from now on;
/// this takes out what is already on screen.
class CommentsAuthorBlocked extends CommentsEvent {
  final String userId;
  const CommentsAuthorBlocked(this.userId);
}

class CommentsToggleLike extends CommentsEvent {
  final String id;
  const CommentsToggleLike(this.id);
}
