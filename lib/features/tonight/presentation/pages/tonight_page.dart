import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/glass/glass_circle_button.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/system/whats_new.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/app_chip.dart';
import 'package:soplay/core/widgets/capsule_button.dart';
import 'package:soplay/core/widgets/side_scroll.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_state.dart';
import 'package:soplay/features/home/presentation/widgets/home_ui_helpers.dart';
import 'package:soplay/features/home/presentation/widgets/title_actions.dart';
import 'package:soplay/features/tonight/data/tonight_pool.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/presentation/bloc/tonight_cubit.dart';
import 'package:soplay/features/tonight/presentation/bloc/tonight_state.dart';
import 'package:soplay/features/tonight/presentation/widgets/tonight_art.dart';
import 'package:soplay/features/tonight/presentation/widgets/tonight_words.dart';

/// "What do we watch tonight?": one title at a time, from what the person
/// already chose first.
class TonightPage extends StatelessWidget {
  const TonightPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) {
      final home = context.read<HomeBloc>().state;
      return TonightCubit(getIt<TonightPool>())..start(
        home: home is HomeLoaded ? home.homeData : null,
        genres: home is HomeLoaded ? home.genres : const [],
        homeFailed: home is HomeError,
      );
    },
    child: BlocListener<HomeBloc, HomeState>(
      listener: (context, home) {
        final cubit = context.read<TonightCubit>();
        if (home is HomeLoaded) cubit.homeLoaded(home.homeData, home.genres);
        if (home is HomeError) cubit.homeFailed();
      },
      child: const _TonightView(),
    ),
  );
}

class _TonightView extends StatefulWidget {
  const _TonightView();

  @override
  State<_TonightView> createState() => _TonightViewState();
}

class _TonightViewState extends State<_TonightView> {
  final PageController _pages = PageController();

  TonightCubit get _cubit => context.read<TonightCubit>();

  @override
  void initState() {
    super.initState();
    unawaited(WhatsNew.markSeen('tonight'));
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Titles behind the one on screen can leave the hand, and a new hand starts
  /// at its first: the pager follows without a slide.
  void _follow(BuildContext context, TonightState state) {
    if (!_pages.hasClients || !_pages.position.haveDimensions) return;
    if (_pages.position.isScrollingNotifier.value) return;
    if (_pages.page?.round() != state.index) _pages.jumpToPage(state.index);
  }

  void _turnTo(int index) {
    HapticFeedback.selectionClick();
    if (isDesktopPlatform || MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _open(TonightCandidate title, {required bool play}) async {
    if (play) HapticFeedback.lightImpact();
    final cubit = _cubit..away();
    await context.push('/detail', extra: tonightArgs(title, play: play));
    if (mounted) cubit.back();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // A phone on its side has the width for one row of buttons and not the
    // height for two.
    final wide = isTvPlatform || size.width >= 840 || size.height < 480;
    final onItsSide = size.width > size.height;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: BlocConsumer<TonightCubit, TonightState>(
        listener: _follow,
        builder: (context, state) => Stack(
          fit: StackFit.expand,
          children: [
            // Everything the pager does, the buttons do.
            ExcludeSemantics(child: _pager(state, wide: onItsSide)),
            TonightShade(wide: onItsSide),
            SafeArea(
              minimum: EdgeInsets.fromLTRB(
                0,
                isTvPlatform ? 27 : 8,
                0,
                isTvPlatform ? 27 : 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _TopBar(),
                  _Questions(state: state),
                  Expanded(
                    child: IgnorePointer(
                      child: _Words(state: state, wide: wide),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: _margin(context)),
                    child: _buttons(state, wide: wide),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pager(TonightState state, {required bool wide}) => PageView.builder(
    controller: _pages,
    allowImplicitScrolling: true,
    itemCount: state.cards.length + 1,
    onPageChanged: _cubit.goTo,
    itemBuilder: (context, i) {
      if (i >= state.cards.length) return const SizedBox.expand();
      final title = state.cards[i];
      return GestureDetector(
        key: ValueKey(title.movie.url),
        onTap: () => _open(title, play: false),
        child: TonightArt(
          movie: title.movie,
          pages: _pages,
          index: i,
          wide: wide,
        ),
      );
    },
  );

  Widget _buttons(TonightState state, {required bool wide}) {
    final title = state.current;
    final previous = RoundIconButton(
      label: 'tonight.previous'.tr(),
      icon: Icons.undo_rounded,
      onTap: state.index > 0 ? () => _turnTo(state.index - 1) : null,
    );
    if (title == null) {
      if (state.asking && state.index == 0) {
        return const SizedBox(height: CapsuleButton.height);
      }
      final filtered = state.mood != null || state.kind != null;
      final again = CapsuleButton(
        key: const ValueKey('tonight.again'),
        label:
            (state.canStartOver
                    ? 'tonight.start_over'
                    : filtered
                    ? 'tonight.any_mood'
                    : 'general.retry')
                .tr(),
        icon: Icons.replay_rounded,
        main: true,
        autofocus: true,
        onTap: state.canStartOver || !filtered
            ? _cubit.startOver
            : _cubit.anyMood,
      );
      final anyMood = CapsuleButton(
        label: 'tonight.any_mood'.tr(),
        icon: Icons.all_inclusive_rounded,
        onTap: _cubit.anyMood,
      );
      return _Rows(
        wide: wide,
        first: again,
        second: state.canStartOver && filtered ? anyMood : null,
        firstRound: state.index > 0 ? previous : null,
      );
    }
    return _Rows(
      wide: wide,
      first: CapsuleButton(
        key: const ValueKey('tonight.watch'),
        label: 'detail.play'.tr(),
        icon: Icons.play_arrow_rounded,
        main: true,
        autofocus: isTvPlatform || isDesktopPlatform,
        onTap: () => _open(title, play: true),
      ),
      firstRound: _Save(title: title),
      second: CapsuleButton(
        label: 'tonight.another'.tr(),
        icon: Icons.arrow_forward_rounded,
        onTap: () => _turnTo(state.index + 1),
      ),
      secondRound: previous,
    );
  }
}

double _margin(BuildContext context) => isTvPlatform ? 48 : 16;

class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(
      start: isTvPlatform ? 48 : 12,
      end: _margin(context),
    ),
    child: Row(
      children: [
        // The remote has a Back of its own.
        if (!isTvPlatform) ...[
          GlassCircleButton(
            icon: Icons.arrow_back_ios_new_rounded,
            semanticLabel: 'general.back'.tr(),
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Semantics(
              header: true,
              child: Text(
                'tonight.title'.tr(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: isTvPlatform ? 22 : 17,
                  fontWeight: FontWeight.w700,
                  height: lineHeightFor(context, 1.2),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Film or series, and the mood. Both optional, both remembered.
class _Questions extends StatelessWidget {
  const _Questions({required this.state});

  final TonightState state;

  @override
  Widget build(BuildContext context) {
    if (!state.showsKinds && state.moods.isEmpty) {
      return const SizedBox.shrink();
    }
    final cubit = context.read<TonightCubit>();
    return SideScroll.chips(
      builder: (scroll) => SingleChildScrollView(
        controller: scroll,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.fromLTRB(_margin(context), 10, _margin(context), 6),
        child: Row(
          spacing: 8,
          children: [
            if (state.showsKinds)
              for (final kind in TonightKind.values)
                _onArt(
                  AppChip(
                    label: tonightKindText(kind),
                    selected: state.kind == kind,
                    onTap: () =>
                        cubit.setKind(state.kind == kind ? null : kind),
                  ),
                ),
            if (state.showsKinds && state.moods.isNotEmpty)
              Container(
                width: 1,
                height: 20,
                color: Colors.white.withValues(alpha: 0.24),
              ),
            for (final mood in state.moods)
              _onArt(
                AppChip(
                  label: mood.labelKey.tr(),
                  selected: state.mood == mood,
                  onTap: () => cubit.setMood(state.mood == mood ? null : mood),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The chip's own fill is made for the app's dark ground.
Widget _onArt(Widget chip) => DecoratedBox(
  decoration: const ShapeDecoration(
    color: Color(0x66000000),
    shape: StadiumBorder(),
  ),
  child: chip,
);

/// The main action over the rest on a phone, all in one line where it fits.
class _Rows extends StatelessWidget {
  const _Rows({
    required this.wide,
    required this.first,
    this.firstRound,
    this.second,
    this.secondRound,
  });

  final bool wide;
  final Widget first;
  final Widget? firstRound;
  final Widget? second;
  final Widget? secondRound;

  @override
  Widget build(BuildContext context) {
    if (wide) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Row(
          spacing: 12,
          children: [
            Flexible(child: first),
            if (second case final second?) Flexible(child: second),
            ?secondRound,
            ?firstRound,
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Column(
        spacing: 10,
        children: [
          Row(
            spacing: 12,
            children: [
              Expanded(child: first),
              ?firstRound,
            ],
          ),
          if (second case final second?)
            Row(
              spacing: 12,
              children: [
                Expanded(child: second),
                ?secondRound,
              ],
            ),
        ],
      ),
    );
  }
}

class _Save extends StatelessWidget {
  const _Save({required this.title});

  final TonightCandidate title;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: TitleListing.changes,
    builder: (context, _) {
      final movie = title.movie;
      final listing = TitleListing.of(
        movie,
        provider: movie.provider.isEmpty ? null : movie.provider,
      );
      final saved = listing.isSaved;
      return RoundIconButton(
        icon: saved ? Icons.check_rounded : Icons.add_rounded,
        label:
            (saved
                    ? 'detail.remove_from_my_list_action'
                    : 'detail.add_to_my_list_action')
                .tr(),
        onTap: listing.isPrivate
            ? null
            : () {
                HapticFeedback.selectionClick();
                final messenger = ScaffoldMessenger.of(context);
                unawaited(
                  saved ? listing.remove(messenger) : listing.add(messenger),
                );
              },
      );
    },
  );
}

/// The title, its facts and why it is here, at the foot of the page.
class _Words extends StatelessWidget {
  const _Words({required this.state, required this.wide});

  final TonightState state;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final title = state.current;
    return Align(
      alignment: AlignmentDirectional.bottomStart,
      // Never scrolled: it cuts the top off instead of overflowing when the
      // window is too low for the words at the reader's size.
      child: SingleChildScrollView(
        reverse: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: _margin(context)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: AnimatedSwitcher(
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (current, previous) => Stack(
                alignment: AlignmentDirectional.bottomStart,
                children: [...previous, ?current],
              ),
              child: title != null
                  ? _TitleWords(
                      key: ValueKey(title.movie.url),
                      title: title,
                      state: state,
                      wide: wide,
                    )
                  : _EndWords(key: const ValueKey('end'), state: state),
            ),
          ),
        ),
      ),
    );
  }
}

class _TitleWords extends StatelessWidget {
  const _TitleWords({
    super.key,
    required this.title,
    required this.state,
    required this.wide,
  });

  final TonightCandidate title;
  final TonightState state;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final facts = tonightFacts(title);
    final size = MediaQuery.sizeOf(context);
    final roomy =
        size.height >= 700 && MediaQuery.textScalerOf(context).scale(10) <= 12;
    final about = roomy ? movieDescription(title.movie) : '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (state.note case final note?) ...[
          _NoteLine(note: note, source: state.sourceName),
          const SizedBox(height: 12),
        ],
        Text(
          movieTitle(title.movie),
          maxLines: size.height < 480 ? 1 : 3,
          overflow: TextOverflow.ellipsis,
          style: _titleStyle(context, wide: wide),
        ),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            facts,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          spacing: 8,
          children: [
            Icon(
              tonightReasonIcon(title.reason),
              size: 18,
              color: AppColors.textPrimary,
            ),
            Flexible(
              child: Text(
                tonightReasonText(context, title),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  height: lineHeightFor(context, 1.25),
                ),
              ),
            ),
          ],
        ),
        if (about.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            about,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _quiet(context),
          ),
        ],
      ],
    );
  }
}

/// Nothing left, nothing at all, or nothing yet.
class _EndWords extends StatelessWidget {
  const _EndWords({super.key, required this.state});

  final TonightState state;

  @override
  Widget build(BuildContext context) {
    if (state.asking) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: Colors.white,
            ),
          ),
          Flexible(
            child: Text(
              'tonight.asking'.tr(namedArgs: {'source': state.sourceName}),
              style: _quiet(context),
            ),
          ),
        ],
      );
    }
    final over = state.canStartOver;
    final filtered = state.mood != null || state.kind != null;
    final body = over
        ? 'tonight.done_body'
        : filtered
        ? 'tonight.nothing_fits'
        : state.offline
        ? 'tonight.empty_offline'
        : 'tonight.empty_body';
    final posters = [
      for (final title in state.cards.reversed) ?title.movie.thumbnail,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (posters.isNotEmpty && MediaQuery.sizeOf(context).height >= 560) ...[
          TonightFan(posters: posters, height: 132),
          const SizedBox(height: 20),
        ],
        Text(
          (over ? 'tonight.done_title' : 'tonight.empty_title').tr(),
          style: _titleStyle(context, wide: false),
        ),
        const SizedBox(height: 8),
        Text(body.tr(), style: _quiet(context)),
      ],
    );
  }
}

class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.note, required this.source});

  final TonightNote note;
  final String source;

  @override
  Widget build(BuildContext context) => Text(
    switch (note) {
      TonightNote.offline => 'tonight.note_offline',
      TonightNote.looking => 'tonight.note_looking',
      TonightNote.noAnswer => 'tonight.note_no_answer',
    }.tr(namedArgs: {'source': source}),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: _quiet(context),
  );
}

TextStyle _titleStyle(BuildContext context, {required bool wide}) => TextStyle(
  color: AppColors.textPrimary,
  fontSize: wide ? 34 : 28,
  fontWeight: FontWeight.w800,
  height: lineHeightFor(context, 1.12),
  letterSpacing: -0.5,
  shadows: const [
    Shadow(color: Colors.black54, blurRadius: 14, offset: Offset(0, 2)),
  ],
);

TextStyle _quiet(BuildContext context) => TextStyle(
  color: AppColors.textSecondary,
  fontSize: 14,
  height: lineHeightFor(context, 1.3),
);
