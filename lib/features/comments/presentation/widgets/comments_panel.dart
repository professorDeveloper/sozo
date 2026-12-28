import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/theme/app_theme.dart';
import 'package:soplay/features/comments/data/social_playback_prefs.dart';
import 'package:soplay/features/comments/domain/entities/comment_entity.dart';
import 'package:soplay/features/comments/domain/spoiler_rules.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/manga/data/chapter_read_store.dart';
import 'package:soplay/features/comments/presentation/blocs/comments_bloc/comments_bloc.dart';
import 'package:soplay/features/comments/presentation/widgets/comment_card.dart';
import 'package:soplay/features/comments/presentation/widgets/comment_compose.dart';
import 'package:soplay/features/comments/presentation/widgets/spoiler_gate.dart';

class CommentsPanel extends StatelessWidget {
  const CommentsPanel({
    super.key,
    required this.provider,
    required this.contentUrl,
    this.episodeKey,
    this.playheadSec,
  });

  final String provider;
  final String contentUrl;

  /// Null for the title's thread; an [EpisodeKey] for one episode's.
  final String? episodeKey;

  /// The player's current second, when the panel is open over playback.
  /// New comments are stamped with it, and comments about later moments stay
  /// hidden until the viewer gets there.
  final int? Function()? playheadSec;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<CommentsBloc>(
      create: (_) => getIt<CommentsBloc>()
        ..add(CommentsInit(
          provider: provider,
          contentUrl: contentUrl,
          episodeKey: episodeKey,
        )),
      child: _CommentsView(
        provider: provider,
        contentUrl: contentUrl,
        episodeKey: episodeKey,
        playheadSec: playheadSec,
      ),
    );
  }
}

class _CommentsView extends StatefulWidget {
  const _CommentsView({
    required this.provider,
    required this.contentUrl,
    this.episodeKey,
    this.playheadSec,
  });

  final String provider;
  final String contentUrl;
  final String? episodeKey;
  final int? Function()? playheadSec;

  @override
  State<_CommentsView> createState() => _CommentsViewState();
}

class _CommentsViewState extends State<_CommentsView> {
  String? _replyTo;
  String? _replyToName;
  String? _editId;
  String _initialText = '';

  /// What was dispatched and has not been confirmed yet.
  ///
  /// The compose box used to clear the moment Send was pressed — before the
  /// request had even been issued, because this panel only adds an event and
  /// returns. When the write then failed, a snackbar said so over an empty
  /// box, and a comment somebody had spent a minute writing was simply gone.
  /// Held here until the bloc reports the write landed, and put back if it
  /// did not.
  _PendingWrite? _pending;

  final ValueNotifier<bool> _spoiler = ValueNotifier<bool>(false);
  final Set<String> _revealed = <String>{};
  late final bool _hideUnwatched = const SocialPlaybackPrefs()
      .hideUnwatchedSpoilers;
  late final bool _episodeFinished = widget.episodeKey == null ||
      !getIt.isRegistered<HistoryService>() ||
      SpoilerRules.episodeFinished(
        widget.episodeKey,
        widget.contentUrl,
        getIt<HistoryService>().getAll(),
        marked: ChapterReadStore().read(widget.provider, widget.contentUrl),
      );

  @override
  void dispose() {
    _spoiler.dispose();
    super.dispose();
  }

  Widget _gate(CommentEntity c, String? currentUserId, Widget card) {
    final visibility = SpoilerRules.visibility(
      spoiler: c.spoiler,
      isOwn: currentUserId != null && currentUserId == c.user.id,
      revealed: _revealed.contains(c.id),
      hideUnwatched: _hideUnwatched,
      episodeKey: c.episodeKey,
      episodeFinished: _episodeFinished,
      atSec: c.atSec,
      playheadSec: widget.playheadSec?.call(),
    );
    return SpoilerGate(
      visibility: visibility,
      onReveal: () => setState(() => _revealed.add(c.id)),
      child: card,
    );
  }

  void _startReply(CommentEntity c) {
    setState(() {
      _replyTo = c.id;
      _replyToName = c.user.nameOrUsername;
      _editId = null;
      _initialText = '';
    });
  }

  void _startEdit(CommentEntity c) {
    setState(() {
      _editId = c.id;
      _initialText = c.text;
      _spoiler.value = c.spoiler;
      _replyTo = null;
      _replyToName = null;
    });
  }

  void _cancel() {
    setState(() {
      _replyTo = null;
      _replyToName = null;
      _editId = null;
      _initialText = '';
    });
    _spoiler.value = false;
  }

  Future<void> _submit(String text) async {
    final bloc = context.read<CommentsBloc>();
    // The whole composing context, not only the text: an edit that failed has
    // to come back as an edit of the same comment, and a reply as a reply to
    // the same person. Restoring the words into a box that had forgotten what
    // they were for would post them as a new top-level comment.
    _pending = _PendingWrite(
      text: text,
      editId: _editId,
      replyTo: _replyTo,
      replyToName: _replyToName,
      spoiler: _spoiler.value,
    );
    if (_editId != null) {
      bloc.add(CommentsEdit(id: _editId!, text: text, spoiler: _spoiler.value));
    } else {
      bloc.add(CommentsCreate(
        text: text,
        parentId: _replyTo,
        spoiler: _spoiler.value,
        atSec: widget.playheadSec?.call(),
      ));
    }
    _cancel();
  }

  /// Puts an unsent comment back in the box.
  void _restorePending() {
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    setState(() {
      _initialText = pending.text;
      _editId = pending.editId;
      _replyTo = pending.replyTo;
      _replyToName = pending.replyToName;
    });
    _spoiler.value = pending.spoiler;
  }

  Widget _buildList(
    BuildContext context,
    CommentsState state,
    CommentsBloc bloc,
    String? currentUserId,
    bool loggedIn,
  ) {
    if (state.loading) {
      return Center(
        child: CircularProgressIndicator(
          color: AppColors.primary,
          strokeWidth: 2.4,
        ),
      );
    }
    if (state.items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.chat_bubble_outline_rounded,
              color: AppColors.textHint,
              size: 48,
            ),
            const SizedBox(height: 12),
            Text(
              'comments.empty_title'.tr(),
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'comments.empty_subtitle'.tr(),
              style: const TextStyle(
                color: AppColors.textHint,
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }
    // Built on demand rather than all at once.
    //
    // `ListView(children: [...])` constructs every child widget before the
    // list decides which of them to lay out — so a title with three hundred
    // comments built three hundred comment trees, each with its own replies,
    // on the frame the tab opened. Layout was already lazy; construction was
    // not, and this is the one list on the detail page that grows without
    // bound as somebody presses "show more".
    //
    // Index 0 is the count header and the last index is the load-more button,
    // so the item count carries both.
    final hasMore = state.hasMore;
    final itemCount = 1 + state.items.length + (hasMore ? 1 : 0);

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: itemCount,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Text(
                  state.total == 1
                      ? 'comments.count_one'.tr()
                      : 'comments.count_other'.tr(args: ['${state.total}']),
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          );
        }

        if (hasMore && index == itemCount - 1) {
          return Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 16),
            child: TextButton(
              onPressed: state.loadingMore
                  ? null
                  : () => bloc.add(const CommentsLoadMore()),
              child: Text(
                state.loadingMore
                    ? 'general.loading'.tr()
                    : 'comments.show_more'.tr(),
              ),
            ),
          );
        }

        final c = state.items[index - 1];
        return _CommentTree(
          // Keyed by the comment, not by position: pressing "show more"
          // appends, and an unkeyed builder would rebuild every tree's state
          // — a half-typed reply among them — against a shifted index.
          key: ValueKey(c.id),
          comment: c,
          replies: state.repliesByParent[c.id] ?? const [],
          repliesLoading: state.repliesLoading.contains(c.id),
          expanded: state.expandedIds.contains(c.id),
          currentUserId: currentUserId,
          canInteract: loggedIn,
          onLike: () => bloc.add(CommentsToggleLike(c.id)),
          onReply: () => _startReply(c),
          onEdit: () => _startEdit(c),
          onDelete: () => _confirmDelete(c),
          onToggle: () => bloc.add(CommentsToggleReplies(c.id)),
          onReplyLike: (id) => bloc.add(CommentsToggleLike(id)),
          onReplyEdit: _startEdit,
          onReplyDelete: _confirmDelete,
          gate: (comment, card) => _gate(comment, currentUserId, card),
        );
      },
    );
  }

  Future<void> _confirmDelete(CommentEntity c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          'comments.delete_confirm_title'.tr(),
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
        ),
        content: Text(
          'comments.delete_confirm_body'.tr(),
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('general.cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'general.delete'.tr(),
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      context.read<CommentsBloc>().add(CommentsDelete(c.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<CommentsBloc, CommentsState>(
      // Also on `submitting`, because that edge is how a write is known to have
      // landed — which is when the held draft can safely be let go of.
      listenWhen: (a, b) =>
          (a.error != b.error && b.error != null) || a.submitting != b.submitting,
      listener: (context, state) {
        if (state.error != null && state.error!.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.error!),
              backgroundColor: AppColors.surface,
              behavior: SnackBarBehavior.floating,
            ),
          );
          // The snackbar is the only thing that used to happen here, over an
          // empty box.
          _restorePending();
        } else if (!state.submitting) {
          _pending = null;
        }
      },
      builder: (context, state) {
        final bloc = context.read<CommentsBloc>();
        final currentUserId = bloc.currentUserId;
        final loggedIn = bloc.isLoggedIn;
        return Column(
          children: [
            Expanded(
              child: _buildList(context, state, bloc, currentUserId, loggedIn),
            ),
            if (!loggedIn)
              const _SignInPrompt()
            else
              Container(
                decoration: BoxDecoration(
                  color: AppColors.background,
                  border: Border(
                    top: BorderSide(color: AppColors.divider, width: 0.6),
                  ),
                ),
                child: CommentCompose(
                  enabled: loggedIn,
                  submitting: state.submitting,
                  onSubmit: _submit,
                  replyTarget: _replyToName,
                  editTarget: _editId,
                  initialText: _initialText,
                  onCancel: _cancel,
                  spoiler: _spoiler,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SignInPrompt extends StatelessWidget {
  const _SignInPrompt();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'comments.sign_in_prompt'.tr(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: () => context.push('/login'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(kButtonRadius),
                ),
              ),
              icon: const Icon(Icons.login_rounded, size: 18),
              label: Text(
                'auth.sign_in'.tr(),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentTree extends StatelessWidget {
  const _CommentTree({
    super.key,
    required this.comment,
    required this.replies,
    required this.repliesLoading,
    required this.expanded,
    required this.currentUserId,
    required this.canInteract,
    required this.onLike,
    required this.onReply,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
    required this.onReplyLike,
    required this.onReplyEdit,
    required this.onReplyDelete,
    this.gate,
  });

  final CommentEntity comment;
  final List<CommentEntity> replies;
  final bool repliesLoading;
  final bool expanded;
  final String? currentUserId;
  final bool canInteract;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onToggle;
  final void Function(String id) onReplyLike;
  final void Function(CommentEntity c) onReplyEdit;
  final void Function(CommentEntity c) onReplyDelete;
  final Widget Function(CommentEntity c, Widget card)? gate;

  Widget _gated(CommentEntity c, Widget card) => gate?.call(c, card) ?? card;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _gated(comment, CommentCard(
          comment: comment,
          isOwner: currentUserId != null && currentUserId == comment.user.id,
          canInteract: canInteract,
          onLike: onLike,
          onReply: onReply,
          onEdit: onEdit,
          onDelete: onDelete,
          onToggleReplies: onToggle,
          repliesExpanded: expanded,
        )),
        if (expanded)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 46),
            child: Column(
              children: [
                if (repliesLoading && replies.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                for (final r in replies)
                  _gated(r, CommentCard(
                    comment: r,
                    compact: true,
                    isOwner:
                        currentUserId != null && currentUserId == r.user.id,
                    canInteract: canInteract,
                    onLike: () => onReplyLike(r.id),
                    onReply: () {},
                    onEdit: () => onReplyEdit(r),
                    onDelete: () => onReplyDelete(r),
                    onToggleReplies: () {},
                    repliesExpanded: false,
                  )),
              ],
            ),
          ),
      ],
    );
  }
}

/// A comment handed to the bloc whose outcome is not known yet.
class _PendingWrite {
  const _PendingWrite({
    required this.text,
    required this.editId,
    required this.replyTo,
    required this.replyToName,
    this.spoiler = false,
  });

  final String text;
  final String? editId;
  final String? replyTo;
  final String? replyToName;
  final bool spoiler;
}
