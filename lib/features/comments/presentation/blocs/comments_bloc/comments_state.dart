part of 'comments_bloc.dart';

class CommentsState {
  final bool loading;
  final bool refreshing;
  final bool loadingMore;
  final bool submitting;
  final List<CommentEntity> items;

  /// Some thread has pages that are not in [items] yet.
  final bool hasMore;
  final int total;
  final Set<String> expandedIds;
  final Map<String, List<CommentEntity>> repliesByParent;
  final Set<String> repliesLoading;
  final String? error;

  /// A thread could not be read, so [items] is not all there is. [error] is
  /// for what the viewer did: a post, a like, one more page.
  final bool loadFailed;

  const CommentsState({
    required this.loading,
    required this.refreshing,
    required this.loadingMore,
    required this.submitting,
    required this.items,
    required this.hasMore,
    required this.total,
    required this.expandedIds,
    required this.repliesByParent,
    required this.repliesLoading,
    required this.error,
    this.loadFailed = false,
  });

  const CommentsState.initial()
      : loading = false,
        refreshing = false,
        loadingMore = false,
        submitting = false,
        items = const [],
        hasMore = false,
        total = 0,
        expandedIds = const <String>{},
        repliesByParent = const <String, List<CommentEntity>>{},
        repliesLoading = const <String>{},
        error = null,
        loadFailed = false;

  CommentsState copyWith({
    bool? loading,
    bool? refreshing,
    bool? loadingMore,
    bool? submitting,
    List<CommentEntity>? items,
    bool? hasMore,
    int? total,
    Set<String>? expandedIds,
    Map<String, List<CommentEntity>>? repliesByParent,
    Set<String>? repliesLoading,
    Object? error = _sentinel,
    bool? loadFailed,
  }) =>
      CommentsState(
        loading: loading ?? this.loading,
        refreshing: refreshing ?? this.refreshing,
        loadingMore: loadingMore ?? this.loadingMore,
        submitting: submitting ?? this.submitting,
        items: items ?? this.items,
        hasMore: hasMore ?? this.hasMore,
        total: total ?? this.total,
        expandedIds: expandedIds ?? this.expandedIds,
        repliesByParent: repliesByParent ?? this.repliesByParent,
        repliesLoading: repliesLoading ?? this.repliesLoading,
        error: identical(error, _sentinel) ? this.error : error as String?,
        loadFailed: loadFailed ?? this.loadFailed,
      );
}

const Object _sentinel = Object();
