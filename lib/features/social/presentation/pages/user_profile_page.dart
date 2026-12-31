import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/features/progress/presentation/widgets/user_badge_line.dart';
import 'package:soplay/features/reports/domain/entities/report_payload.dart';
import 'package:soplay/features/reports/presentation/widgets/report_sheet.dart';
import 'package:soplay/features/social/data/social_service.dart';
import 'package:soplay/features/social/domain/social_models.dart';
import 'package:soplay/features/social/presentation/cursor_pager.dart';
import 'package:soplay/features/social/presentation/pages/friends_page.dart';
import 'package:soplay/features/social/presentation/widgets/activity_card.dart';
import 'package:soplay/features/social/presentation/widgets/relation_actions.dart';
import 'package:soplay/features/social/presentation/widgets/social_widgets.dart';
import 'package:soplay/features/achievements/domain/achievements.dart';
import 'package:soplay/features/achievements/presentation/widgets/achievement_medal.dart';
import 'package:soplay/features/achievements/presentation/widgets/achievement_sheets.dart';

/// Someone's public card and, when they allow it, their recent activity.
class UserProfilePage extends StatefulWidget {
  const UserProfilePage({super.key, required this.username});

  final String username;

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  final SocialService _social = getIt<SocialService>();
  late final CursorPager<ActivityItem> _activity = CursorPager(
    fetch: (cursor) =>
        _social.remote.userActivity(widget.username, cursor: cursor),
    idOf: (a) => a.id,
  );

  SocialProfile? _profile;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _activity.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await _social.remote.profile(widget.username);
      if (!mounted) return;
      setState(() {
        _profile = p;
        _error = null;
      });
      if (p.canSeeActivity) await _activity.refresh();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _onRelation(SocialRelation relation, String? requestId) {
    final p = _profile;
    if (p == null) return;
    setState(
      () => _profile = p.copyWith(
        relation: relation,
        requestId: requestId,
        clearRequest: requestId == null,
      ),
    );
    // Becoming or ceasing to be friends can change what this viewer may see.
    _load();
  }

  Future<void> _report() async {
    final p = _profile;
    if (p == null) return;
    final sent = await showReportSheet(
      context,
      targetType: ReportTargetType.user,
      targetId: p.user.id,
    );
    if (sent && mounted) {
      showSocialSnack(context, 'comments.report_submitted'.tr());
    }
  }

  Future<void> _block() async {
    final p = _profile;
    if (p == null) return;
    if (!await confirmBlock(context, p.user) || !mounted) return;
    try {
      await _social.block(p.user.id);
      if (!mounted) return;
      showSocialSnack(context, 'social.blocked_snack'.tr(args: [p.user.name]));
      context.pop();
    } catch (e) {
      if (mounted) showSocialSnack(context, socialErrorText(e));
    }
  }

  Future<void> _deleteActivity(ActivityItem item) async {
    final ok = await confirmSocial(
      context,
      title: 'social.activity_delete'.tr(),
      body: 'social.activity_delete_body'.tr(),
      confirm: 'general.delete'.tr(),
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await _social.remote.deleteActivity(item.id);
      _activity.removeWhere((a) => a.id == item.id);
    } catch (e) {
      if (mounted) showSocialSnack(context, socialErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    final self = p?.relation == SocialRelation.self;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        title: Text(
          '@${widget.username}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (p != null && !self)
            PopupMenuButton<String>(
              color: AppColors.surface,
              onSelected: (v) => v == 'report' ? _report() : _block(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'report',
                  child: Text(
                    'comments.report'.tr(),
                    style: const TextStyle(color: AppColors.textPrimary),
                  ),
                ),
                PopupMenuItem(
                  value: 'block',
                  child: Text(
                    'social.action_block'.tr(),
                    style: const TextStyle(color: AppColors.errorLight),
                  ),
                ),
              ],
            ),
          if (self)
            IconButton(
              tooltip: 'social.privacy_title'.tr(),
              icon: const Icon(Icons.shield_outlined),
              onPressed: () async {
                await context.push('/friends/privacy');
                _load();
              },
            ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        backgroundColor: AppColors.surface,
        onRefresh: _load,
        child: _body(p),
      ),
    );
  }

  Widget _body(SocialProfile? p) {
    if (p == null) {
      if (_error == null) {
        return Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        );
      }
      final gone =
          _error is SocialException &&
          (_error as SocialException).kind == SocialError.notFound;
      return gone
          ? SocialStateView(
              icon: Icons.person_off_outlined,
              title: 'social.profile_unavailable'.tr(),
              body: 'social.profile_unavailable_body'.tr(),
            )
          : SocialStateView.error(_error, _load);
    }
    return ListenableBuilder(
      listenable: _activity,
      builder: (context, _) => NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (p.canSeeActivity && n.metrics.extentAfter < 400) {
            _activity.loadMore();
          }
          return false;
        },
        child: MaxWidthBox(
          maxWidth: 640,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: _Header(profile: p, onRelation: _onRelation),
              ),
              if (p.achievements case final badges?
                  when badges.unlockedCount > 0)
                SliverToBoxAdapter(child: _Badges(view: badges)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    'social.profile_activity'.tr().toUpperCase(),
                    style: const TextStyle(
                      color: AppColors.textHint,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
              ..._activitySlivers(p),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: MediaQuery.paddingOf(context).bottom + 24,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _activitySlivers(SocialProfile p) {
    final self = p.relation == SocialRelation.self;
    if (!p.canSeeActivity) {
      return [
        SliverToBoxAdapter(
          child: SocialStateView(
            scrollable: false,
            icon: Icons.lock_outline_rounded,
            title: 'social.activity_hidden_title'.tr(),
            body: p.relation == SocialRelation.friends
                ? 'social.activity_hidden_friend'.tr()
                : 'social.activity_hidden_body'.tr(),
          ),
        ),
      ];
    }
    if (!_activity.loaded) {
      return [
        SliverToBoxAdapter(
          child: _activity.error != null
              ? SocialStateView.error(_activity.error, _activity.refresh)
              : Padding(
                  padding: const EdgeInsets.all(40),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                ),
        ),
      ];
    }
    if (_activity.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: SocialStateView(
            scrollable: false,
            icon: Icons.history_toggle_off_rounded,
            title: 'social.profile_activity_empty'.tr(),
            body: self ? 'social.profile_activity_empty_self'.tr() : null,
          ),
        ),
      ];
    }
    final items = _activity.items;
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.separated(
          itemCount: items.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            if (i >= items.length) {
              return SocialListFooter(
                loading: _activity.loadingMore,
                failed: _activity.error != null,
                onRetry: _activity.loadMore,
              );
            }
            return ActivityCard(
              item: items[i],
              showActor: false,
              onDelete: self ? () => _deleteActivity(items[i]) : null,
            );
          },
        ),
      ),
    ];
  }
}

/// Every badge this person has earned, each one open to a closer look.
class _Badges extends StatelessWidget {
  const _Badges({required this.view});

  final AchievementsView view;

  @override
  Widget build(BuildContext context) {
    final ids = view.earnedIds;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${'achievements.title'.tr().toUpperCase()} · ${view.unlockedCount}/${view.total}',
            style: const TextStyle(
              color: AppColors.textHint,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.surface, AppColors.background],
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFFFFA94D).withValues(alpha: 0.14),
                width: 0.7,
              ),
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final columns = (box.maxWidth / 82).floor().clamp(3, 6);
                final width = box.maxWidth / columns;
                return Wrap(
                  runSpacing: 12,
                  children: [
                    for (final id in ids)
                      SizedBox(
                        width: width,
                        child: InkWell(
                          mouseCursor: clickCursor,
                          borderRadius: BorderRadius.circular(12),
                          onTap: () =>
                              openAchievement(context, view: view, id: id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              children: [
                                AchievementBadge(
                                  id: id,
                                  tier: view.medalOf(id),
                                  size: 50,
                                  glow: false,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  AchievementDef.of(id).nameKey.tr(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The badges this person chose to show, and how many they have in all.
class _Showcase extends StatelessWidget {
  const _Showcase({required this.view});

  final AchievementsView view;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final id in view.showcase.take(3))
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: InkWell(
                  mouseCursor: clickCursor,
                  customBorder: const CircleBorder(),
                  onTap: () => openAchievement(context, view: view, id: id),
                  child: AchievementBadge(
                    id: id,
                    tier: view.medalOf(id),
                    size: 48,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'achievements.unlocked_n'.tr(
            args: ['${view.unlockedCount}', '${view.total}'],
          ),
          style: const TextStyle(color: AppColors.textHint, fontSize: 12),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.profile, required this.onRelation});

  final SocialProfile profile;
  final RelationChanged onRelation;

  @override
  Widget build(BuildContext context) {
    final user = profile.user;
    final count = profile.friendsCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.05),
            width: 0.5,
          ),
        ),
        child: Column(
          children: [
            SocialAvatar(user: user, size: 84),
            const SizedBox(height: 12),
            UserBadgeLine(
              name: user.name,
              decoration: user.decoration,
              showTitle: true,
              center: true,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '@${user.username}',
              style: const TextStyle(color: AppColors.textHint, fontSize: 13),
            ),
            if (profile.achievements case final badges?
                when badges.showcase.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Showcase(view: badges),
            ],
            if (count != null) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$count',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'social.tab_friends'.tr(),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ],
            if (profile.relation == SocialRelation.self) ...[
              const SizedBox(height: 12),
              Text(
                'social.profile_self'.tr(),
                style: const TextStyle(color: AppColors.textHint, fontSize: 12),
              ),
            ] else ...[
              const SizedBox(height: 16),
              RelationActions(
                user: user,
                relation: profile.relation,
                requestId: profile.requestId,
                acceptsRequests: profile.acceptsRequests,
                onChanged: onRelation,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
