import 'dart:ui' as ui;

import 'package:soplay/core/ui/decode_width.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/edition/title_address.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_about_tab.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/download/presentation/download_messages.dart';
import 'package:soplay/features/download/presentation/widgets/download_choice_sheet.dart';
import 'dart:async';
import 'dart:math' show max;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/player/source_ladder.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/core/widgets/star_prompt_banner.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/banners/presentation/widgets/banners_carousel.dart';
import 'package:soplay/features/cloudflare/cloudflare_solver.dart';
import 'package:soplay/features/detail/domain/download_choices.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';
import 'package:soplay/features/detail/domain/main_action.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/episodes_args.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/presentation/blocs/detail_bloc/detail_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/episodes_bloc/episodes_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_event.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_state.dart';
import 'package:soplay/features/history/data/chapter_read.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/my_list/presentation/widgets/folder_choices.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/tracker/data/release_watch.dart';
import 'package:soplay/features/tracker/domain/release_entry.dart';
import 'package:soplay/features/tracker/presentation/widgets/follow_bell.dart';
import 'package:soplay/features/tracker/presentation/widgets/release_callout.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/moments/domain/moment.dart';
import 'package:soplay/features/moments/presentation/title_moments.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/presentation/widgets/add_to_folder_sheet.dart';
import 'package:soplay/features/private_list/data/private_mover.dart';
import 'package:soplay/features/private_list/presentation/private_unlock.dart';
import 'package:soplay/core/system/share_sheet.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/notifications/presentation/widgets/notification_priming.dart';
import 'package:soplay/features/detail/presentation/widgets/player_engine_sheet.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_relations_tab.dart';
import 'package:soplay/features/detail/domain/entities/source_notice.dart';
import 'package:soplay/features/detail/presentation/widgets/alternate_source_sheet.dart';
import 'package:soplay/features/detail/presentation/widgets/source_notice_sheet.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_cast_tab.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_comments_tab.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_tab_panes.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_tab_strip.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_episode_strip.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_header_layout.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_hero.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_info.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_more_menu.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_save_sheet.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_related.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_screenshots.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_skeleton.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_circle_button.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_preview_skeleton.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_waiting_line.dart';
import 'package:soplay/core/widgets/app_tab_bar.dart';
import 'package:soplay/core/widgets/poster_hero.dart';
import 'package:soplay/features/detail/domain/entities/external_links.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'package:soplay/features/detail/domain/entities/subtitle_entity.dart';
import 'package:soplay/features/detail/domain/services/episode_title.dart';
import 'package:soplay/features/detail/data/title_prefs_store.dart';
import 'package:soplay/features/detail/data/title_relations.dart';
import 'package:soplay/features/watch_party/presentation/party_entry.dart';
import 'package:soplay/features/watch_party/domain/entities/party_content.dart';
import 'package:soplay/features/jellyfin/domain/jellyfin_server.dart';
import 'package:soplay/features/download/presentation/batch_confirm.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/download_picks.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';
import 'package:soplay/features/detail/presentation/widgets/download_picks_sheet.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_next_title.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/domain/services/episode_window.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/detail/domain/services/prepared_stream.dart';
import 'package:soplay/features/detail/domain/services/resume_point.dart';
import 'package:soplay/features/detail/domain/services/saved_title_mover.dart';
import 'package:soplay/features/detail/domain/services/source_failover.dart';
import 'package:soplay/features/detail/presentation/widgets/external_links_sheet.dart';
import 'package:soplay/features/detail/presentation/widgets/load_error_text.dart';
import 'package:soplay/features/detail/presentation/widgets/main_action_text.dart';
import 'package:soplay/features/download/domain/entities/download_request.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/download/presentation/widgets/offline_copy_banner.dart';
import 'package:soplay/features/support/presentation/widgets/support_suggestion.dart';
import 'package:soplay/features/support/data/support_models.dart';

/// From the status bar to the back button. It is on screen from the first
/// frame to the last, whatever is under it, and stays put.
const double _barInset = 6;

class DetailPage extends StatelessWidget {
  const DetailPage({super.key, required this.args});
  final DetailArgs args;

  /// The provider the page was opened with, or — when none was given — the
  /// catalogue the link itself belongs to. See [Catalogue.forUrl].
  String? get _provider =>
      args.provider ??
      Catalogue.forUrl(
        args.contentUrl,
        current: getIt<HiveService>().getCurrentProvider(),
      )?.id;

  @override
  Widget build(BuildContext context) {
    final provider = _provider;
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => getIt<DetailBloc>()
            ..add(
              DetailLoad(
                args.contentUrl,
                provider: provider,
                hint: args.preview,
              ),
            ),
        ),
        BlocProvider(create: (_) => getIt<EpisodesBloc>()),
        BlocProvider(create: (_) => getIt<FavoriteBloc>()),
      ],
      child: _DetailScaffold(
        contentUrl: args.contentUrl,
        provider: provider,
        autoPlay: args.autoPlay,
        resumeEpisodeIndex: args.resumeEpisodeIndex,
        startEpisode: args.startEpisode,
        startPositionMs: args.startPositionMs,
        startFromHistory: args.startFromHistory,
        preview: args.preview,
        heroTag: args.heroTag,
        focusEpisode: args.focusEpisode,
      ),
    );
  }
}

class _DetailScaffold extends StatefulWidget {
  const _DetailScaffold({
    required this.contentUrl,
    this.provider,
    this.autoPlay = false,
    this.resumeEpisodeIndex,
    this.startEpisode,
    this.startPositionMs,
    this.startFromHistory = false,
    this.preview,
    this.heroTag,
    this.focusEpisode,
  });
  final String contentUrl;
  final String? provider;
  final bool autoPlay;
  final int? resumeEpisodeIndex;
  final int? startEpisode;
  final int? startPositionMs;
  final bool startFromHistory;

  /// What the caller already knew about this title — poster, name, year.
  /// Enough to draw the top of the page before the request lands.
  final MovieEntity? preview;
  final String? heroTag;
  final int? focusEpisode;

  @override
  State<_DetailScaffold> createState() => _DetailScaffoldState();
}

class _DetailScaffoldState extends State<_DetailScaffold> {
  /// Set by the first autoplay: a reload can build the page again.
  bool _autoPlayed = false;

  late final Catalogue? _catalogue = Catalogue.fromId(widget.provider);

  /// The addresses this catalogue title has been known by on this visit.
  late final Set<String> _urls = {if (_catalogue != null) widget.contentUrl};

  /// Loads the page again from what it was opened with. A catalogue title has
  /// its source's url and id on screen, and those are not the title's own.
  void _reload({bool silent = false}) => context.read<DetailBloc>().add(
    DetailLoad(
      widget.contentUrl,
      provider: widget.provider,
      hint: widget.preview,
      silent: silent,
    ),
  );

  /// A source picked by hand is this catalogue title's from now on.
  Future<void> _onSourcePicked(String providerId, String contentUrl) async {
    final catalogue = _catalogue;
    if (catalogue == null) return;
    final source = getIt<ProviderManager>().getProvider(providerId);
    await getIt<CatalogueResolver>().choose(
      catalogue.id,
      widget.contentUrl,
      CatalogueLink(
        providerId: providerId,
        providerName: source?.name ?? providerId,
        contentUrl: contentUrl,
        catalogueId: catalogue.id,
        providerImage: source?.image ?? '',
      ),
    );
    if (mounted) _reload(silent: true);
  }

  Future<void> _onLoaded(DetailLoaded state) async {
    final favorites = context.read<FavoriteBloc>();
    final filed = state.filedAs ?? state.detail;
    if (_catalogue != null) {
      final earlier = _urls.difference({filed.contentUrl});
      // A weak match may be another title, with a life of its own.
      if (state.settled || Catalogue.isId(filed.provider)) {
        _urls.add(filed.contentUrl);
      }
      if (state.settled && earlier.isNotEmpty) {
        await getIt<SavedTitleMover>().move(earlier, _entityOf(filed));
        if (favorites.isClosed) return;
      }
      await getIt<PrivateListService>().alsoAt(filed.contentUrl, {
        state.detail.contentUrl,
      });
      if (favorites.isClosed) return;
    }
    favorites.add(
      FavoriteLoad(
        contentUrl: filed.contentUrl,
        provider: filed.provider,
        isFavorited: filed.isFavorited,
        aliases: {..._urls},
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        bottomNavigationBar: kStoreEdition
            ? null
            : const StarPromptBanner(
                margin: EdgeInsets.fromLTRB(12, 0, 12, 12),
                safeBottom: true,
              ),
        // The scaffold takes the bottom inset away for its bottom bar, and the
        // star prompt is there, at no height, on every visit.
        body: _KeepBottomInset(
          bottom: MediaQuery.paddingOf(context).bottom,
          child: MultiBlocListener(
            listeners: [
              BlocListener<DetailBloc, DetailState>(
                listenWhen: (prev, curr) {
                  if (curr is! DetailLoaded) return false;
                  if (prev is! DetailLoaded) return true;
                  return prev.detail.contentUrl != curr.detail.contentUrl ||
                      prev.detail.isFavorited != curr.detail.isFavorited ||
                      prev.settled != curr.settled;
                },
                listener: (context, state) {
                  if (state is DetailLoaded) unawaited(_onLoaded(state));
                },
              ),
              BlocListener<DetailBloc, DetailState>(
                listenWhen: (_, curr) =>
                    curr is DetailLoaded && curr.reloadError != null,
                listener: (context, state) {
                  if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
                  if (state is DetailLoaded) {
                    _showSnackOn(context, loadErrorText(state.reloadError!));
                  }
                },
              ),
            ],
            child: BlocBuilder<DetailBloc, DetailState>(
              builder: (context, state) {
                return switch (state) {
                  // A shimmer here threw away what the caller already handed
                  // us. The poster, the title and the year came in with the tap
                  // and are correct; only the description, cast and episodes are
                  // genuinely unknown. Showing grey boxes over all of it also
                  // gave the Hero nothing to land on, so the poster flew out of
                  // the grid and vanished into a placeholder.
                  DetailInitial() || DetailLoading() => Stack(
                    children: [
                      if (preview != null)
                        _LoadingPreview(
                          preview: preview,
                          heroTag: widget.heroTag,
                          source: _awaitedName,
                          onFindOther: kStoreEdition
                              ? null
                              : () => _findOther(context, _awaited),
                        )
                      else
                        const DetailSkeleton(),
                      _BackOnlyBar(onBack: () => _goBack(context)),
                    ],
                  ),
                  // Built on DetailLoaded alone.
                  //
                  // There used to be a second skeleton here, held until
                  // FavoriteBloc left FavoriteInitial — but FavoriteLoad is only
                  // dispatched from the listener above, as an async event, so
                  // there was ALWAYS at least one shimmer frame after the real
                  // detail was already in memory. The poster finished its flight
                  // into a header that then blinked back to grey.
                  //
                  // Nothing downstream needed the wait: the top bar has its own
                  // BlocBuilder<FavoriteBloc> and already branches on
                  // showListAction. It also removes a latent lock-up — a silent
                  // DetailLoaded refresh that skips DetailLoading would strand
                  // the page on the skeleton for good.
                  final DetailLoaded state => Builder(
                    builder: (context) {
                      return _DetailView(
                        detail: state.detail,
                        previewPoster: preview?.thumbnail,
                        previewBanner: preview?.banner,
                        // A catalogue title was loaded from the source found
                        // for it, and everything downstream — episodes, play,
                        // download — must ask that source, not the catalogue.
                        provider: state.via?.providerId ?? widget.provider,
                        via: state.via,
                        resolvingSource: state.resolving,
                        miss: state.miss,
                        filedAs: state.filedAs,
                        aliases: _urls,
                        offline: state.offline,
                        autoPlay: widget.autoPlay && !_autoPlayed,
                        onAutoPlayed: () => _autoPlayed = true,
                        onReload: _reload,
                        onSourcePicked: _onSourcePicked,
                        resumeEpisodeIndex: widget.resumeEpisodeIndex,
                        startEpisode: widget.startEpisode,
                        startPositionMs: widget.startPositionMs,
                        startFromHistory: widget.startFromHistory,
                        heroTag: widget.heroTag,
                        focusEpisode: widget.focusEpisode,
                      );
                    },
                  ),
                  DetailError(:final message, provider: final failed) =>
                    _buildError(context, message, failed),
                  _ => const SizedBox.shrink(),
                };
              },
            ),
          ),
        ),
      ),
    );
  }

  /// The source a slow load is waiting for: the one a catalogue title is
  /// known to play from, once there is one.
  CatalogueLink? get _awaitedLink {
    final catalogue = _catalogue;
    return catalogue == null
        ? null
        : getIt<CatalogueResolver>().remembered(
            catalogue.id,
            widget.contentUrl,
          );
  }

  String get _awaited =>
      _awaitedLink?.providerId ??
      widget.provider ??
      getIt<HiveService>().getCurrentProvider();

  String _awaitedName() {
    final link = _awaitedLink;
    final name = sourceName(_awaited, saved: link?.providerName);
    return name.isEmpty ? 'profile.provider'.tr() : name;
  }

  Future<void> _findOther(BuildContext context, String provider) =>
      _findOtherSources(
        context,
        title: widget.preview?.title.trim() ?? '',
        year: widget.preview?.year,
        provider: provider,
        onPicked: _onSourcePicked,
      );

  Widget _buildError(BuildContext context, String message, String? failed) {
    final preview = widget.preview;
    final title = preview?.title.trim() ?? '';
    final provider =
        failed ?? widget.provider ?? getIt<HiveService>().getCurrentProvider();
    return _ErrorView(
      message: loadErrorText(message),
      title: title,
      poster: preview?.thumbnail,
      provider: widget.provider,
      content: widget.contentUrl,
      onRetry: _reload,
      onFindOther: kStoreEdition || title.isEmpty
          ? null
          : () => _findOther(context, provider),
      onSolveCloudflare: _canSolve(message, provider)
          ? () async {
              final ok = await requestCloudflareSolve(context, provider);
              if (ok && mounted) _reload();
            }
          : null,
      onBack: () => _goBack(context),
    );
  }

  void _goBack(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/main');
    }
  }
}

FavoriteEntity _entityOf(DetailEntity detail) => FavoriteEntity(
  provider: detail.provider,
  contentUrl: detail.contentUrl,
  title: detail.title,
  thumbnail: detail.thumbnail ?? '',
);

/// Whether [message] is a challenge on a source the solver can open.
bool _canSolve(String message, String provider) =>
    !kStoreEdition &&
    isCloudflareError(message) &&
    const {'an:', 'mn:', 'cs:', 'my:'}.any(provider.startsWith);

void _showSnackOn(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppColors.surface,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: message.length > 60 ? 5 : 2),
      ),
    );
}

/// Finds [title] on another source without leaving the page, and opens it
/// there: a film or a series in the player at [from], a manga or a novel on
/// the source's own page, with its chapters.
///
/// The episode is matched by NUMBER on the other source, because two
/// catalogues rarely agree on where a season starts — and landing someone on
/// the wrong episode of the right show is worse than saying this source cannot
/// continue from there.
Future<void> _findOtherSources(
  BuildContext context, {
  required String title,
  required int? year,
  required String provider,
  required Future<void> Function(String providerId, String contentUrl) onPicked,
  ResumePoint from = const ResumePoint(),
}) async {
  if (kStoreEdition) return;
  final category = getIt<HiveService>().providerCategory(provider);
  if (provider.contentMode != ContentMode.video) {
    final source = await AlternateSourceSheet.pickToRead(
      context,
      title: title,
      year: year,
      provider: provider,
      category: category,
    );
    if (source == null) return;
    await onPicked(source.provider.id, source.item.url);
    if (!context.mounted) return;
    context.push(
      '/detail',
      extra: DetailArgs(
        contentUrl: source.item.url,
        provider: source.provider.id,
        preview: source.item,
      ),
    );
    return;
  }
  final args = await AlternateSourceSheet.show(
    context,
    title: title,
    year: year,
    provider: provider,
    category: category,
    episodeNumber: from.episode,
    seasonEpisode: from.place,
    resumeAt: from.at,
  );
  if (args == null) return;
  final url = args.contentUrl;
  if (url != null && url.isNotEmpty) await onPicked(args.provider, url);
  if (!context.mounted) return;
  if (!await confirmPlayerEngine(context) || !context.mounted) return;
  context.push('/player', extra: args);
}

class _KeepBottomInset extends StatelessWidget {
  const _KeepBottomInset({required this.bottom, required this.child});

  final double bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(padding: media.padding.copyWith(bottom: bottom)),
      child: child,
    );
  }
}

class _DetailView extends StatefulWidget {
  const _DetailView({
    required this.detail,
    this.previewPoster,
    this.previewBanner,
    this.provider,
    this.via,
    this.resolvingSource = false,
    this.miss,
    this.filedAs,
    this.aliases = const {},
    this.offline = false,
    this.autoPlay = false,
    required this.onAutoPlayed,
    required this.onReload,
    required this.onSourcePicked,
    this.resumeEpisodeIndex,
    this.startEpisode,
    this.startPositionMs,
    this.startFromHistory = false,
    this.heroTag,
    this.focusEpisode,
  });
  final DetailEntity detail;

  /// The poster this page was opened from, for a source that sends none.
  final String? previewPoster;
  final String? previewBanner;

  /// Opened from the copy saved with the downloads. See [DetailLoaded.offline].
  final bool offline;
  final String? provider;

  /// The source this title was found on, when it came from a catalogue.
  final CatalogueLink? via;

  /// The search for that source has not finished. See [DetailLoaded.resolving].
  final bool resolvingSource;

  /// Why it found nothing. See [DetailLoaded.miss].
  final CatalogueMiss? miss;

  /// See [DetailLoaded.filedAs].
  final DetailEntity? filedAs;

  /// Every address this title may be saved under.
  final Set<String> aliases;

  /// False once it has played: see [onAutoPlayed].
  final bool autoPlay;
  final VoidCallback onAutoPlayed;

  final void Function({bool silent}) onReload;
  final Future<void> Function(String providerId, String contentUrl)
  onSourcePicked;
  final int? resumeEpisodeIndex;

  /// From a `/play` link. See [DetailArgs.startEpisode].
  final int? startEpisode;
  final int? startPositionMs;
  final bool startFromHistory;
  final String? heroTag;

  /// The new episode a release notification was about. See
  /// [DetailArgs.focusEpisode].
  final int? focusEpisode;

  @override
  State<_DetailView> createState() => _DetailViewState();
}

class _DetailViewState extends State<_DetailView>
    with TickerProviderStateMixin {
  /// Not `final`: a catalogue title arrives twice, and the second arrival can
  /// carry a different set of tabs. See [_bindTo].
  late TabController _tabController;
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _bodyPlayKey = GlobalKey();
  final GlobalKey _tabStripKey = GlobalKey();

  /// The three-dot button, so its menu can hang off it.
  final GlobalKey _moreButtonKey = GlobalKey();

  /// Scroll offset at which the tab strip reaches the app bar and pins.
  /// Measured while scrolling; stays infinite until then so that a tab switch
  /// before any scrolling never moves the page.
  double _tabsPinOffset = double.infinity;

  final ValueNotifier<double> _collapse = ValueNotifier<double>(0);

  /// Whether the header is still near enough the top for a flight to make
  /// sense on the way back.
  ///
  /// The Hero stays in the tree while the page is scrolled — invisible under
  /// the scrim, but with an unchanged global rect. Pressing back from there
  /// animated a full-opacity poster out of nothing near the top edge, into a
  /// grid the viewer could not see. Dropping the tag makes Hero find no
  /// partner and the pop falls back to the route's own fade, which is what a
  /// scrolled page should do.
  ///
  /// Read when a flight STARTS, so flipping it mid-scroll costs one rebuild
  /// rather than one per frame.
  final ValueNotifier<bool> _heroActive = ValueNotifier<bool>(true);
  final ValueNotifier<bool> _showPill = ValueNotifier<bool>(false);

  /// The page is passing under the tab strip, which then carries the glass
  /// for the bar above it too: one pane, not two with a seam.
  final ValueNotifier<bool> _stripPinned = ValueNotifier<bool>(false);
  final BackdropKey _barBackdrop = BackdropKey();

  List<String> _tabs = const [];
  double _collapseRange = 1;
  bool _isFollowing = false;

  /// The release this page was opened for, while its card is up.
  ReleaseEntry? _release;

  /// The callout was shown and sent away. Remembered so that the second
  /// arrival of a catalogue title does not put it back up: see [_bindTo].
  bool _calloutDismissed = false;

  /// Handed to the episode list the next time it opens, then spent.
  int? _focusOnOpen;

  /// What the main button said when it was tapped, spent by the first episode
  /// list it opens. Null leaves that list to be browsed.
  MainAction? _asked;

  /// The episode list as this page last loaded it.
  PlaybackEntity? _loaded;

  /// That list is on its way, and the page keeps a place for it.
  bool _preparing = false;
  Timer? _prepareTimer;

  /// Lets the poster land first, and asks nothing for a page that was opened
  /// by mistake.
  static const Duration _prepareAfter = Duration(milliseconds: 400);

  /// Fetches the episode list before anything is tapped.
  void _prepareEpisodes({bool again = false}) {
    _prepareTimer?.cancel();
    final asks =
        !widget.offline &&
        !widget.resolvingSource &&
        !Catalogue.isId(widget.detail.provider);
    _preparing = asks && _loaded == null;
    if (!asks || (_loaded != null && !again)) return;
    void ask() => context.read<EpisodesBloc>().add(
      EpisodesPrepare(
        widget.detail.contentUrl,
        provider: widget.provider,
        again: again,
        // The reload asked the catalogue anew, not the source.
        fresh: again && widget.via != null,
      ),
    );
    // At once after a refresh: a tap must not be answered with the old list.
    if (again) return ask();
    _prepareTimer = Timer(_prepareAfter, () {
      if (mounted) ask();
    });
  }

  void _onPrepared(EpisodesInitial state) {
    // Asked for before the source changed.
    if (state.contentUrl != widget.detail.contentUrl ||
        state.provider != widget.provider) {
      return;
    }
    setState(() {
      _preparing = false;
      final playback = state.prepared;
      if (playback == null) return;
      _loaded = playback;
      _episodesOffline = false;
      final notice = playback.notice ?? SourceNotice.noPlayer;
      if (!playback.playable && !notice.playable) {
        _unplayable = notice;
        _showPill.value = false;
      }
      unawaited(_prepareStream(playback));
    });
  }

  /// Looks up the stream of something already begun. A title being looked at
  /// for the first time is left alone: most of those are never played.
  Future<void> _prepareStream(PlaybackEntity playback) async {
    final action = _mainAction;
    if (action.kind != MainActionKind.resume &&
        action.kind != MainActionKind.next) {
      return;
    }
    if (!playback.playable || playback.provider.opensReader) return;
    final url = widget.detail.contentUrl;
    final episode = playback.isSerial
        ? playback.episodes
              .where((e) => e.episode == action.episode)
              .firstOrNull
        : _needsResolve(playback)
        ? playback.episodes.firstOrNull
        : null;
    if (episode == null) return;
    final local = getIt<GetDownloadsUseCase>().localVideo(
      contentUrl: url,
      episodeNumber: playback.isSerial ? episode.episode : null,
    );
    if (local != null) return;
    await getIt<PreparedStream>().prepare(
      provider: playback.provider,
      ref: episode.mediaRef,
      lang: playback.isSerial
          ? languageToResolve(
              episode,
              TitlePrefsStore().langFor(playback.provider, url) ??
                  getIt<HiveService>().getPreferredMediaLang(),
            )
          : null,
    );
  }

  /// A film whose payload names a page to look into, not a stream.
  static bool _needsResolve(PlaybackEntity playback) =>
      playback.type == 'webview-extract' ||
      (playback.playerSrc?.isEmpty ?? true);

  /// Whether the page has, or is about to have, episodes to show.
  bool get _showsStrip {
    if (widget.offline ||
        _unplayable != null ||
        widget.detail.provider.opensReader) {
      return false;
    }
    final loaded = _loaded;
    return loaded == null
        ? widget.detail.isSerial && (_preparing || widget.resolvingSource)
        : loaded.isSerial && loaded.episodes.length > 1;
  }

  KnownRun get _run => KnownRun(
    episodes: _loaded?.episodes ?? const [],
    total: _loaded?.total ?? 0,
    newest: max(
      getIt<FollowService>().get(_filed.contentUrl)?.lastEpisodeCount ?? 0,
      _release?.episode ?? 0,
    ),
  );

  MainAction get _mainAction {
    final item = getIt<HistoryService>().get(widget.detail.contentUrl);
    return mainActionOf(
      item,
      reader: widget.detail.provider.opensReader,
      read: item != null && chapterRead(item),
      run: _run,
    );
  }

  /// Watched or read to the end, and not merely as far as is known.
  bool get _isFinished {
    if (widget.offline || Catalogue.isId(widget.detail.provider)) return false;
    if (widget.detail.isSerial && _loaded == null) return false;
    return _mainAction.kind == MainActionKind.again;
  }

  /// A `/play` link's place, spent by the first play it starts.
  late int? _linkEpisode = widget.startEpisode;
  late int? _linkPositionMs = widget.startPositionMs;

  /// The link's position if one is still unspent, else [fallback].
  Duration _startOr(Duration fallback) {
    final ms = _linkPositionMs;
    _linkPositionMs = null;
    _linkEpisode = null;
    return ms == null ? fallback : Duration(milliseconds: ms);
  }

  /// The title as My List, the private list and follows know it.
  DetailEntity get _filed => widget.filedAs ?? widget.detail;

  FavoriteEntity get _entity => _entityOf(_filed);

  /// Everything on this page that is keyed on the title's identity — which is
  /// its `contentUrl`, and which a catalogue title does not have yet when the
  /// page first builds.
  ///
  /// `DetailBloc._loadFromCatalogue` emits twice: once with AniList's own
  /// `anilist.co/...` url and `resolving: true`, then again with the url of
  /// the source it found. Follows are stored under the SOURCE url, and
  /// `ReleaseWatch.markOpened` matches on it too, so reading both once in
  /// `initState` asked about a url nothing is filed under: an already-followed
  /// title opened from a catalogue showed an empty bell, and its NEW badge
  /// never cleared because `markOpened` returned early on the miss.
  ///
  /// The tab set belongs here for the same reason — the second arrival can
  /// bring cast or screenshots the first one did not — and when it changes the
  /// controller has to be rebuilt, or `DetailTabPanes` indexes past the end of
  /// the shorter list.
  void _bindTo(DetailEntity detail) {
    _isFollowing = _readFollowing();
    // Not put back up once it has been sent away: the card is dismissed for
    // this visit, not for this url.
    if (!_calloutDismissed) {
      _release = releaseForCallout(
        _filed.contentUrl,
        widget.focusEpisode,
        reading: detail.provider.opensReader,
      );
    }
    // Opening the title is what "seen" means for the feed and its NEW badge.
    for (final url in {_filed.contentUrl, ...widget.aliases}) {
      unawaited(getIt<ReleaseWatch>().markOpened(url));
    }

    final tabs = _tabsOf(detail);
    if (listEquals(_tabs, tabs)) return;
    final open = _tabs.isEmpty ? 0 : tabs.indexOf(_tabs[_tabController.index]);
    _tabs = tabs;
    final old = _tabController;
    old.removeListener(_onTabChanged);
    _tabController = TabController(
      length: _tabs.length,
      initialIndex: open < 0 ? 0 : open,
      vsync: this,
    );
    _tabController.addListener(_onTabChanged);
    // Disposed a frame later, not here. `AppTabBar` and `DetailTabPanes` are
    // still holding the old one until they rebuild, and both detach from it by
    // calling `removeListener` on its animation — which asserts if the
    // controller has already been disposed.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  static List<String> _tabsOf(DetailEntity detail) => [
    // First for a title that came with a record: the record is the point
    // of a catalogue page. A source's page has no such tab.
    if (_hasAbout(detail)) 'About',
    if (detail.related.isNotEmpty)
      'Similar'
    // The page opens on the first tab, and Relations may turn out empty.
    else if (_hasCast(detail))
      'Cast',
    // Always offered, because whether there is anything to show cannot be
    // known without asking AniList — and asking on every detail load would
    // pay for it on every title nobody opens the tab for.
    'Relations',
    if (detail.related.isNotEmpty && _hasCast(detail)) 'Cast',
    'Comments',
    if (detail.screenshots.isNotEmpty) 'Screenshots',
  ];

  static bool _hasCast(DetailEntity detail) =>
      detail.cast.isNotEmpty || (detail.director?.trim().isNotEmpty ?? false);

  /// Whether the About tab would have anything in it.
  ///
  /// A record on its own is not enough: a thin one carries no facts, no tags
  /// and no airing date, and `DetailAboutTab` then drew nothing at all — so
  /// the page opened on a viewport-tall void with a tab strip over it.
  static bool _hasAbout(DetailEntity detail) {
    final record = detail.record;
    if (record == null) return false;
    return record.facts.isNotEmpty ||
        record.tags.isNotEmpty ||
        record.nextAiringAt != null;
  }

  @override
  void initState() {
    super.initState();
    // Built before _bindTo, which replaces it only if the tab set it computes
    // differs from the empty one this starts from — which it always does on
    // the first pass.
    _tabController = TabController(length: 0, vsync: this);
    getIt<FollowService>().revision.addListener(_onFollowsChanged);
    _bindTo(widget.detail);
    _scrollController.addListener(_onScroll);
    _prepareEpisodes();
    if (widget.autoPlay && !widget.resolvingSource) _autoPlay();
  }

  void _autoPlay() {
    widget.onAutoPlayed();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (widget.resumeEpisodeIndex != null) _asked = _mainAction;
      _onPrimaryAction();
    });
  }

  @override
  void didUpdateWidget(_DetailView old) {
    super.didUpdateWidget(old);
    // The resolved url has landed: everything keyed on the title's identity
    // was read against the catalogue's placeholder and has to be read again.
    // A reload can also bring other tabs under the same url.
    final reloaded = !identical(old.detail, widget.detail);
    if (reloaded) _unplayable = null;
    final moved =
        old.detail.contentUrl != widget.detail.contentUrl ||
        old.provider != widget.provider;
    if (moved) _loaded = null;
    if (old.detail.contentUrl != widget.detail.contentUrl) {
      _bindTo(widget.detail);
    } else if (old.filedAs?.contentUrl != widget.filedAs?.contentUrl ||
        !listEquals(_tabs, _tabsOf(widget.detail))) {
      _bindTo(widget.detail);
    }
    if (reloaded || moved || old.resolvingSource != widget.resolvingSource) {
      _prepareEpisodes(again: _loaded != null);
    }
    // A tap is waiting for the list of the source before this one.
    if (moved && _loadingEpisodes) {
      Catalogue.isId(widget.detail.provider)
          ? _cancelPlaybackLoad()
          : _loadEpisodes();
    }
    // Opened to play, but a catalogue title had no source to play from yet.
    if (widget.autoPlay && old.resolvingSource && !widget.resolvingSource) {
      _autoPlay();
    }
  }

  /// No setState: [DetailTabPanes] listens to the controller itself, and
  /// rebuilding this page rebuilt the header and both bars on every switch.
  void _onTabChanged() {
    if (!_tabController.indexIsChanging) return;
    _settleOnTabs();
  }

  /// Tabs differ wildly in height — thirty related posters against an empty
  /// cast list. Switching while scrolled deep into a tall tab left the scroll
  /// position past the end of the short one, and the viewport snapped. Riding
  /// back to the tab strip lands on a position every tab can hold.
  void _settleOnTabs() {
    if (!_scrollController.hasClients) return;
    if (!_tabsPinOffset.isFinite) return;
    if (_scrollController.offset <= _tabsPinOffset) return;
    _scrollController.animateTo(
      _tabsPinOffset,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  double _swipeAccum = 0;

  /// How wide a band at the directional start edge this page keeps its hands
  /// off, so the route's own back gesture can have it.
  ///
  /// `_bloomPage` deliberately hands iOS a `MaterialPage` "so the edge swipe
  /// survives", and the theme maps iOS to `CupertinoPageTransitionsBuilder` —
  /// but Cupertino's back-gesture recognizer lives on the route, i.e. as an
  /// ancestor of this page, and an ancestor loses the arena to a descendant
  /// that also wants the drag. The tab pane's recognizer covered the whole
  /// pane, so a swipe from the left edge switched tabs instead of going back,
  /// and edge-back only worked while the finger started in the header.
  ///
  /// The recognizer declines the pointer outright rather than merely ignoring
  /// the drag: refusing to enter the arena is what lets the route's own
  /// recognizer win it.
  static const double _backEdgeBand = 24;

  /// Whether a touch down here belongs to the route's back gesture.
  ///
  /// Android is left alone on purpose: nothing there competes for the edge,
  /// and the full-width swipe is the better affordance.
  bool _onBackEdge(Offset globalPosition) {
    if (defaultTargetPlatform != TargetPlatform.iOS) return false;
    if (!mounted) return false;
    final width = MediaQuery.sizeOf(context).width;
    // `ui.TextDirection`, because easy_localization pulls intl's unrelated
    // `TextDirection` into this file's scope.
    return Directionality.of(context) == ui.TextDirection.rtl
        ? globalPosition.dx >= width - _backEdgeBand
        : globalPosition.dx <= _backEdgeBand;
  }

  void _onSwipeStart(DragStartDetails _) {
    _swipeAccum = 0;
  }

  void _onSwipeUpdate(DragUpdateDetails details) {
    _swipeAccum += details.primaryDelta ?? 0;
  }

  void _onSwipeEnd(DragEndDetails details) {
    // The next tab is on the left where the strip runs right to left.
    final forward = Directionality.of(context) == ui.TextDirection.rtl
        ? -1.0
        : 1.0;
    final velocity = (details.primaryVelocity ?? 0) * forward;
    final distance = _swipeAccum * forward;
    final i = _tabController.index;
    final goNext = (velocity < -80) || (distance < -40);
    final goPrev = (velocity > 80) || (distance > 40);
    if (goNext && i < _tabs.length - 1) {
      _swipeTo(i + 1);
    } else if (goPrev && i > 0) {
      _swipeTo(i - 1);
    }
    _swipeAccum = 0;
  }

  /// A tap on a tab ticks by itself.
  void _swipeTo(int tab) {
    unawaited(HapticFeedback.selectionClick());
    _tabController.animateTo(tab);
  }

  void _onScroll() {
    final offset = _scrollController.offset;
    final v = (offset / _collapseRange).clamp(0.0, 1.0);
    // Both ends are always told: at 1 the artwork leaves the bar's glass.
    if (v != _collapse.value &&
        (v == 0 || v == 1 || (v - _collapse.value).abs() > 0.005)) {
      _collapse.value = v;
    }

    // Assigned only on a change: a ValueNotifier notifies on every set, and
    // this one drives a rebuild of the whole header.
    final active = v < 0.4;
    if (active != _heroActive.value) _heroActive.value = active;

    final pinLine = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final stripBox =
        _tabStripKey.currentContext?.findRenderObject() as RenderBox?;
    if (stripBox != null && stripBox.hasSize) {
      final top = stripBox.localToGlobal(Offset.zero).dy;
      if (top > pinLine) _tabsPinOffset = offset + (top - pinLine);
    }

    final renderBox =
        _bodyPlayKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) {
      // No Play on the page, so none in the bar either.
      _showPill.value = false;
    } else if (renderBox.hasSize) {
      final pos = renderBox.localToGlobal(Offset.zero);
      final topThreshold = pinLine - 4;
      final hidden = (pos.dy + renderBox.size.height) < topThreshold;
      if (hidden != _showPill.value) {
        _showPill.value = hidden;
      }
    }
  }

  @override
  void dispose() {
    _prepareTimer?.cancel();
    getIt<FollowService>().revision.removeListener(_onFollowsChanged);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _collapse.dispose();
    _heroActive.dispose();
    _showPill.dispose();
    _stripPinned.dispose();
    _preparingDownload.dispose();
    super.dispose();
  }

  String _tabLabel(String tab) => switch (tab) {
    'About' => 'detail.about'.tr(),
    'Similar' => 'detail.similar'.tr(),
    'Relations' => 'detail.relations'.tr(),
    'Cast' => 'movie.cast'.tr(),
    'Comments' => 'detail.comments'.tr(),
    'Screenshots' => 'detail.screenshots'.tr(),
    _ => tab,
  };

  Widget _buildTabPane(DetailEntity detail, String tab) => switch (tab) {
    'About' when detail.record != null => DetailAboutTab(
      record: detail.record!,
    ),
    'Similar' => DetailRelatedSection(related: detail.related),
    'Relations' => DetailRelationsTab(query: RelationsQuery.of(detail)),
    'Cast' => DetailCastTab(
      cast: detail.cast,
      director: detail.director,
      provider: detail.provider,
    ),
    'Comments' => DetailCommentsTab(
      provider: detail.provider,
      contentUrl: detail.contentUrl,
      record: detail.record,
    ),
    'Screenshots' => DetailScreenshotsSection(screenshots: detail.screenshots),
    _ => const SizedBox.shrink(),
  };

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/main');
    }
  }

  void _showSnack(String message) => _showSnackOn(context, message);

  /// Plays: the episode being watched, or the first one. The list has its own
  /// button. Chapters are still picked from their list.
  void _onPlayTap() {
    unawaited(HapticFeedback.lightImpact());
    if (_loadingEpisodes) return;
    _clearPlayIntent();
    _asked = _mainAction;
    _onPrimaryAction();
  }

  /// Forgets what the last Play, Download or release card was after, so that
  /// one given up on does not decide what the next one opens.
  void _clearPlayIntent() {
    _asked = null;
    _focusOnOpen = null;
    _after = _AfterLoad.play;
  }

  bool get _loadingEpisodes =>
      context.read<EpisodesBloc>().state is EpisodesLoading;

  void _loadEpisodes({bool again = false}) {
    // One request does for both.
    _prepareTimer?.cancel();
    context.read<EpisodesBloc>().add(
      EpisodesLoad(
        widget.detail.contentUrl,
        provider: widget.provider,
        again: again,
      ),
    );
  }

  void _onBrowseEpisodes() {
    if (_loadingEpisodes) return;
    _clearPlayIntent();
    _onPrimaryAction();
  }

  void _onPrimaryAction() {
    // A catalogue title with no source has nothing to play yet. The app bar
    // pill reaches here too, so the redirect lives here rather than only on
    // the body's button.
    if (Catalogue.isId(widget.detail.provider)) {
      // Unless the automatic search is still running, in which case a second
      // fan-out over the same sources for the same title is the one thing that
      // cannot help.
      if (widget.resolvingSource) return;
      _onFindOtherSources();
      return;
    }
    if (_playLocalMovie()) return;
    if (_loadingEpisodes) return;
    _loadEpisodes();
  }

  /// A downloaded film plays from disk without asking the source anything.
  bool _playLocalMovie() {
    final downloads = getIt<GetDownloadsUseCase>();
    final local = downloads.localVideo(contentUrl: widget.detail.contentUrl);
    if (local == null) return false;
    unawaited(_openLocalMovie(local, downloads.thumbnailOf(local.item)));
    return true;
  }

  Future<void> _openLocalMovie(LocalVideo local, String? thumbnail) async {
    final detail = widget.detail;
    if (!await confirmPlayerEngine(context) || !mounted) return;
    context.push(
      '/player',
      extra: PlayerArgs(
        title: detail.title,
        year: detail.year,
        provider: local.item.provider,
        headers: const {},
        contentUrl: detail.contentUrl,
        thumbnail: thumbnail ?? detail.thumbnail,
        movieUrl: local.url,
        type: local.type,
        showDownloadAction: false,
        resumePosition: _startOr(_mainAction.at),
      ),
    );
  }

  /// The last episode list came from the saved copy; the list page says so.
  bool _episodesOffline = false;

  /// What the source said about this title, once it has said anything.
  ///
  /// Kept in state because the answer only arrives when the playback payload
  /// does — after Play has been pressed once — and a Play button that is known
  /// to lead nowhere should not keep offering itself. Set only for a notice the
  /// source called unplayable; a serial resolved as a film still plays, through
  /// its episode list.
  SourceNotice? _unplayable;

  /// Play, download and a watch party need the same thing first — the
  /// provider's playback payload — and it arrives asynchronously through the
  /// bloc. Rather than a second loader, the intent is remembered and the one
  /// result is routed when it lands.
  _AfterLoad _after = _AfterLoad.play;

  /// Gives up on the episode-list fetch the loading overlay is standing over.
  void _cancelPlaybackLoad() {
    _clearPlayIntent();
    context.read<EpisodesBloc>().add(const EpisodesReset());
    _prepareEpisodes();
  }

  /// Play or Download came back with nothing. What was asked for is kept until
  /// the sheet is answered, so that trying again asks for the same.
  Future<void> _onPlayFailed(String message) async {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      _clearPlayIntent();
      _showSnack(loadErrorText(message));
      return;
    }
    final provider = widget.provider ?? widget.detail.provider;
    final next = await showActionSheet<_AfterFailure>(
      context,
      header: _FailureHeader(
        title: widget.detail.title,
        message: loadErrorText(message),
      ),
      actions: [
        if (_canSolve(message, provider))
          SheetAction(
            value: _AfterFailure.solve,
            icon: Icons.shield_outlined,
            label: 'cloudflare.solve'.tr(),
          ),
        SheetAction(
          value: _AfterFailure.retry,
          icon: Icons.refresh_rounded,
          label: 'general.try_again'.tr(),
        ),
        if (!kStoreEdition)
          SheetAction(
            value: _AfterFailure.findOther,
            icon: Icons.travel_explore_rounded,
            label: 'detail.find_other_sources'.tr(),
          ),
      ],
    );
    if (!mounted) return;
    switch (next) {
      case _AfterFailure.retry:
        _loadEpisodes(again: true);
      case _AfterFailure.solve:
        final solved = await requestCloudflareSolve(context, provider);
        if (!mounted) return;
        solved ? _loadEpisodes(again: true) : _clearPlayIntent();
      case _AfterFailure.findOther:
        _clearPlayIntent();
        await _onFindOtherSources();
      case null:
        _clearPlayIntent();
    }
  }

  void _onDownloadAction() {
    if (Catalogue.isId(widget.detail.provider)) {
      _onFindOtherSources();
      return;
    }
    if (_loadingEpisodes || _preparingDownload.value) return;
    _clearPlayIntent();
    _after = _AfterLoad.download;
    _loadEpisodes();
  }

  /// A party plays from the source on every phone in it: not a title without
  /// one, nor a plugin's or a home server's the others do not have.
  bool get _canWatchTogether {
    final provider = widget.detail.provider;
    return !widget.offline &&
        _unplayable == null &&
        !Catalogue.isId(provider) &&
        !provider.opensReader &&
        !provider.startsWith('cs:') &&
        !provider.startsWith(JellyfinServer.prefix);
  }

  void _onWatchTogether() {
    if (_loadingEpisodes) return;
    _clearPlayIntent();
    _after = _AfterLoad.party;
    _loadEpisodes();
  }

  int _runsAsked = 0;

  /// The part of a run that [episode] is in. Null when the viewer has gone on
  /// to something else before it came.
  Future<List<EpisodeEntity>?> _runAround(
    PlaybackEntity playback,
    int? episode,
  ) async {
    final asked = ++_runsAsked;
    final near = episode == null
        ? null
        : await episodesAround(
            episode,
            playback,
            source: getIt<GetEpisodesUseCase>(),
            contentUrl: widget.detail.contentUrl,
            provider: playback.provider,
          );
    if (!mounted || asked != _runsAsked) return null;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return null;
    return near ?? playback.episodes;
  }

  Future<void> _startParty(PlaybackEntity playback) async {
    if (!playback.playable) {
      _onSourceNotice(playback.notice ?? SourceNotice.noPlayer, playback);
      return;
    }
    final url = widget.detail.contentUrl;
    final wanted = _mainAction.episode;
    final episodes = await _runAround(playback, wanted);
    if (!mounted || episodes == null) return;
    final found = episodes.where((e) => e.episode == wanted).firstOrNull;
    if (found == null && wanted != null && episodes.length < playback.total) {
      _showSnack('player.episode_page_failed'.tr());
      return;
    }
    final episode = found ?? episodes.firstOrNull;
    final ref = episode?.mediaRef ?? '';
    if (ref.isEmpty) {
      _showSnack('watch_party.not_available'.tr());
      return;
    }
    await showCreatePartySheet(
      context,
      content: PartyContent(
        provider: playback.provider,
        contentUrl: url,
        mediaRef: ref,
        title: widget.detail.title,
        thumbnail: widget.detail.thumbnail,
        episode: playback.isSerial ? episode!.episode : null,
        lang: playback.isSerial
            ? languageToResolve(
                episode!,
                TitlePrefsStore().langFor(playback.provider, url) ??
                    getIt<HiveService>().getPreferredMediaLang(),
              )
            : null,
      ),
    );
  }

  /// Asks which episodes of a series to download.
  Future<void> _pickDownloads(PlaybackEntity playback) async {
    final url = widget.detail.contentUrl;
    final current = _mainAction.episode;
    final run = await _runAround(playback, current);
    if (!mounted || run == null) return;
    final downloads = getIt<GetDownloadsUseCase>();
    final picks = DownloadPicks.of(
      run,
      current: current,
      watched: getIt<WatchedEpisodes>().of(playback.provider, url, among: run),
      here: {
        for (final e in run)
          if (downloads.byId(
                DownloadRequest.videoId(
                  contentUrl: url,
                  episodeNumber: e.episode,
                ),
              )
              case final DownloadItem item
              when item.status != DownloadStatus.failed &&
                  item.status != DownloadStatus.missing)
            e.episode,
      },
      whole: playback.episodes.length >= playback.total,
    );
    if (picks.isEmpty) {
      _openEpisodes(playback);
      return;
    }
    final picked = await showDownloadPicks(
      context,
      picks,
      title: widget.detail.title,
    );
    if (picked == null || !mounted) return;
    if (picked.isEmpty) {
      _openEpisodes(playback);
      return;
    }
    if (picked.length >= kLargeBatch &&
        !await confirmLargeBatch(
          context,
          range: episodeRangeText(picked),
          count: picked.length,
        )) {
      return;
    }
    if (!mounted) return;
    // Taken now: the batch may well end after this page has gone.
    final messenger = ScaffoldMessenger.of(context);
    final title = widget.detail.title;
    final done = getIt<DownloadBatchQueue>().add(
      DownloadTitle(
        contentUrl: url,
        provider: playback.provider,
        title: title,
        thumbnail: widget.detail.thumbnail,
      ),
      [for (final e in picked) (episode: e, place: run.indexOf(e))],
      reader: false,
    );
    _showSnack('detail.download_preparing'.tr());
    final message = downloadBatchMessage(await done);
    if (message == null || !messenger.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(mounted ? message : '$title · $message'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Where "download" goes once the payload is in.
  ///
  /// Which episodes of a series is a real question: the usual answers are
  /// offered, and the list with its own buttons is one of them. Chapters are
  /// always picked there.
  void _handleDownload(PlaybackEntity playback) {
    // Nothing to download either, for the same reason there is nothing to
    // play: the source has said it holds no file for this title.
    if (!playback.playable) {
      _onSourceNotice(playback.notice ?? SourceNotice.noPlayer, playback);
      return;
    }
    if (playback.provider.opensReader || playback.isSerial) {
      if (playback.episodes.isEmpty) {
        unawaited(_onPlayFailed('detail.no_episodes'));
        return;
      }
      if (playback.provider.opensReader || _episodesOffline) {
        _openEpisodes(playback);
      } else {
        unawaited(_pickDownloads(playback));
      }
      return;
    }
    unawaited(_prepareDownload(playback));
  }

  /// A film's file is being looked for. Can take a minute.
  final ValueNotifier<bool> _preparingDownload = ValueNotifier<bool>(false);

  /// Tells a search that was cancelled from the one asked for after it.
  int _downloadTry = 0;

  Future<void> _prepareDownload(PlaybackEntity playback) async {
    final attempt = ++_downloadTry;
    final router = GoRouter.of(context).routerDelegate;
    final here = router.currentConfiguration;
    _preparingDownload.value = true;
    try {
      await _downloadMovie(
        playback,
        // Not over the player, or another page opened in the meantime.
        wanted: () =>
            mounted &&
            attempt == _downloadTry &&
            router.currentConfiguration == here,
      );
    } finally {
      if (mounted && attempt == _downloadTry) _preparingDownload.value = false;
    }
  }

  void _cancelDownload() {
    _downloadTry++;
    _preparingDownload.value = false;
  }

  Future<void> _downloadMovie(
    PlaybackEntity playback, {
    required bool Function() wanted,
  }) async {
    // Whether this is already queued, running or finished is the repository's
    // question — it is the only thing that can also tell whether a row marked
    // "downloaded" still has a file behind it. Asking here meant a stale row
    // blocked the very re-download that would have repaired it.
    var url = _pickMovieUrl(playback);
    var headers = playback.headers;
    var sources = playback.videoSources;
    var type = playback.type;
    var subtitles = const <SubtitleEntity>[];

    // An embed page rather than a stream: the same resolve the player does on
    // open. Downloading the page would produce an unplayable HTML file.
    final ref = playback.episodes.isNotEmpty
        ? playback.episodes.first.mediaRef
        : '';
    final needsResolve =
        playback.type == 'webview-extract' ||
        playback.type == 'iframe' ||
        url == null ||
        url.isEmpty;
    if (needsResolve && ref.isNotEmpty) {
      final result = await getIt<ResolveMediaUseCase>()(
        ref: ref,
        provider: playback.provider,
      );
      if (!wanted()) return;
      if (result is Success<MediaResolveEntity> &&
          result.value.videoUrl.isNotEmpty) {
        final prepared = await getIt<DownloadRequestBuilder>().prepareVideo(
          result.value,
        );
        if (!wanted()) return;
        final media = prepared.media;
        if (media == null) {
          _showSnack(downloadBuildFailureMessage(prepared.failure!));
          return;
        }
        url = media.videoUrl;
        headers = media.headers;
        sources = media.videoSources;
        type = media.type;
        if (result.value.subtitles.isNotEmpty) {
          subtitles = result.value.subtitles;
        }
      }
    }

    if (url == null || url.isEmpty) {
      _showSnack('detail.download_resolve_failed'.tr());
      return;
    }

    if (!DownloadChoices.isDownloadableUrl(
          url: url,
          type: type,
          hasDirective: false,
        ) ||
        sources.any((s) => s.type == 'iframe' || s.type == 'webview-extract')) {
      final prepared = await getIt<DownloadRequestBuilder>().prepareVideo(
        MediaResolveEntity(
          videoUrl: url,
          headers: headers,
          type: type,
          videoSources: sources,
        ),
      );
      if (!wanted()) return;
      final media = prepared.media;
      if (media == null) {
        _showSnack(downloadBuildFailureMessage(prepared.failure!));
        return;
      }
      url = media.videoUrl;
      headers = media.headers;
      sources = media.videoSources;
      type = media.type;
    }

    if (!mounted) return;
    final selection = await chooseDownload(
      context,
      url: url,
      headers: headers,
      type: type,
      sources: sources,
    );
    if (!mounted || selection == null) return;
    _preparingDownload.value = false;

    final outcome = await getIt<EnqueueDownloadUseCase>()(
      DownloadRequest.video(
        contentUrl: widget.detail.contentUrl,
        provider: playback.provider,
        title: widget.detail.title,
        sourceUrl: selection.url,
        videoHeight: selection.height,
        type: selection.type,
        thumbnailUrl: widget.detail.thumbnail,
        headers: selection.headers,
        mediaRef: ref,
        subtitles: subtitles,
      ),
    );
    if (!mounted) return;
    final id = DownloadRequest.videoId(contentUrl: widget.detail.contentUrl);
    final status = getIt<GetDownloadsUseCase>().byId(id)?.status;
    _showSnack(
      outcome == EnqueueOutcome.alreadyPresent &&
              status != DownloadStatus.completed
          ? 'detail.download_in_progress'.tr()
          : downloadOutcomeMessage(outcome),
    );
    if (outcome == EnqueueOutcome.started) {
      unawaited(
        primeNotificationsForFirstDownload(
          context,
          titleHint: widget.detail.title,
        ),
      );
    }
  }

  void _toggleMyList() {
    final entity = _entity;
    context.read<FavoriteBloc>().add(
      FavoriteToggle(
        contentUrl: entity.contentUrl,
        provider: entity.provider,
        title: entity.title,
        thumbnail: entity.thumbnail,
      ),
    );
  }

  void _readFavorite({required bool isFavorited}) =>
      context.read<FavoriteBloc>().add(
        FavoriteLoad(
          contentUrl: _filed.contentUrl,
          provider: _filed.provider,
          isFavorited: isFavorited,
          aliases: {...widget.aliases},
        ),
      );

  Future<void> _onMoveToPrivate() async {
    // This one wipes the title's history and takes it out of My List, and it
    // is reachable from a long-press — the gesture with the least confirmation
    // of any on the page. A heavier tick is the acknowledgement.
    unawaited(HapticFeedback.mediumImpact());
    if (!await requestPrivateUnlock(context)) return;
    if (!mounted) return;

    final more = await getIt<PrivateMover>().moveIn(_entity, _addresses);
    if (!mounted) return;
    _readFavorite(isFavorited: false);
    _showSnack(
      (more ? 'app_lock.moved_to_private_quiet' : 'app_lock.moved_to_private')
          .tr(),
    );
  }

  /// Everywhere this title may have been kept under.
  Set<String> get _addresses => {
    _filed.contentUrl,
    widget.detail.contentUrl,
    ...widget.aliases,
  };

  Future<void> _showPrivateActions() async {
    if (!await requestPrivateUnlock(context) || !mounted) return;
    await showSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textHint,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(
                  Icons.playlist_add_rounded,
                  color: AppColors.textSecondary,
                ),
                title: Text(
                  'app_lock.move_to_my_list'.tr(),
                  style: const TextStyle(color: AppColors.textPrimary),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _moveFromPrivateToMyList();
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.errorLight,
                ),
                title: Text(
                  'app_lock.remove_from_private'.tr(),
                  style: const TextStyle(color: AppColors.errorLight),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _removeFromPrivate();
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _moveFromPrivateToMyList() async {
    await getIt<PrivateMover>().moveOut(_entity, _addresses);
    if (!mounted) return;
    _readFavorite(isFavorited: true);
    _showSnack('detail.added_to_my_list'.tr());
  }

  Future<void> _removeFromPrivate() async {
    for (final url in _addresses) {
      await getIt<PrivateListService>().remove(url);
    }
    if (!mounted) return;
    _readFavorite(isFavorited: false);
    _showSnack('app_lock.removed_from_private'.tr());
  }

  /// Finds this title on another source, keeping the viewer's place in it.
  Future<void> _onFindOtherSources() {
    // Its list would open over whatever is picked here.
    if (_loadingEpisodes) _cancelPlaybackLoad();
    return _findOtherSources(
      context,
      title: widget.detail.title,
      year: widget.detail.year,
      provider: widget.detail.provider,
      from: _resumePoint,
      onPicked: widget.onSourcePicked,
    );
  }

  ResumePoint get _resumePoint {
    final item = getIt<HistoryService>().get(widget.detail.contentUrl);
    return ResumePoint.of(item, read: item != null && chapterRead(item));
  }

  /// A film this source gave no stream for. The player moves on to another
  /// source by itself when one fails; without this, a film that never reached
  /// the player only flashed [message].
  Future<void> _playElsewhere(String message) async {
    final detail = widget.detail;
    final failover = SourceFailover.instance;
    if (kStoreEdition ||
        detail.provider.contentMode != ContentMode.video ||
        !failover.shouldMove(detail.title, null, detail.provider)) {
      await _onPlayFailed(message);
      return;
    }
    _showSnack(loadErrorText(message));
    final asked = splitEpisodeTitle(detail.title);
    final from = _resumePoint;
    final samePlace = asked.episode == null || asked.episode == from.episode;
    final args = await AlternateSourceSheet.show(
      context,
      title: asked.title,
      year: detail.year,
      provider: detail.provider,
      category: getIt<HiveService>().providerCategory(detail.provider),
      episodeNumber: asked.episode,
      resumeAt: samePlace ? from.at : Duration.zero,
      auto: true,
      skip: failover.failedFor(detail.title, null),
    );
    if (args == null) {
      failover.decline(detail.title, null);
      return;
    }
    failover.moved(detail.title, null, args.title);
    if (!mounted || !await confirmPlayerEngine(context) || !mounted) return;
    context.push('/player', extra: args);
  }

  Future<void> _toggleFollow() =>
      toggleFollow(context, _filed, aliases: widget.aliases);

  bool _readFollowing() => {
    _filed.contentUrl,
    ...widget.aliases,
  }.any(getIt<FollowService>().isFollowed);

  void _onFollowsChanged() {
    final now = _readFollowing();
    if (mounted && now != _isFollowing) setState(() => _isFollowing = now);
  }

  /// "Watch episode 12" on the release card: the list, opened on it.
  void _openRelease() {
    final release = _release;
    if (release == null || _loadingEpisodes) return;
    _clearPlayIntent();
    _focusOnOpen = release.fromEpisode;
    _onPrimaryAction();
  }

  /// The public link to this title — the one Share sends and Copy hands over.
  String? get _shareLink => titleShareLink(
    contentUrl: widget.detail.contentUrl,
    provider: widget.detail.provider,
  );

  void _onShare() {
    ShareSheet.of(
      _moreButtonKey.currentContext ?? context,
    ).text([widget.detail.title, ?_shareLink].join('\n'));
  }

  /// Everything this title could be saved into, from the tick that already
  /// means "keep this".
  void _openSaveSheet() {
    unawaited(HapticFeedback.lightImpact());
    showDetailSaveSheet(
      context,
      entity: _entity,
      saved: context.read<FavoriteBloc>(),
      showFollow: widget.detail.isSerial,
      following: _isFollowing,
      folders: _isPrivate
          ? null
          : FolderChoices(
              title: _entity,
              urls: _addresses,
              names: _folderNames,
              folds: true,
              onChanged: _rereadFavorite,
            ),
      onToggleMyList: _toggleMyList,
      onToggleFollow: _toggleFollow,
      onMoveToPrivate: _onMoveToPrivate,
      onPrivateActions: _showPrivateActions,
    );
  }

  Future<void> _onAddToFolder() async {
    await showAddToFolder(
      context,
      title: _entity,
      urls: _addresses,
      names: _folderNames,
    );
    if (mounted) _rereadFavorite();
  }

  List<String> get _folderNames => widget.detail.genres.map(genreText).toList();

  bool get _isPrivate => _addresses.any(getIt<PrivateListService>().contains);

  void _rereadFavorite() {
    final saved = context.read<FavoriteBloc>().state;
    _readFavorite(isFavorited: saved is FavoriteReady && saved.isInList);
  }

  void _showMoreMenu() {
    final detail = widget.detail;
    final favState = context.read<FavoriteBloc>().state;
    showDetailMoreMenu(
      context,
      anchorKey: _moreButtonKey,
      entity: _entity,
      showFollow: detail.isSerial,
      isFollowing: _isFollowing,
      onToggleFollow: _toggleFollow,
      onFindSources: kStoreEdition ? null : _onFindOtherSources,
      onWatchTogether: _canWatchTogether ? _onWatchTogether : null,
      onAddToFolder: _isPrivate ? null : _onAddToFolder,
      onShare: _onShare,
      shareUrl: _shareLink,
      // Moving a title to the private list was a long-press on the + button and
      // nothing else — a gesture the app had to run a coaching overlay to teach.
      inPrivate: favState is FavoriteReady && favState.inPrivate,
      onMoveToPrivate: _onMoveToPrivate,
      onPrivateActions: _showPrivateActions,
    );
  }

  void _handlePlayback(PlaybackEntity playback) {
    // The source has declared this title unplayable. Starting a player against
    // it would spin on nothing, and the episode list behind it is empty by the
    // same declaration, so the honest move is to say what happened and offer
    // the one step that can still work.
    if (!playback.playable) {
      _onSourceNotice(playback.notice ?? SourceNotice.noPlayer, playback);
      return;
    }
    // A reading source ALWAYS goes through the chapter list, even when it
    // reports a single chapter (one-shots, and Mangayomi novels that expose one
    // entry). Falling through to the movie path would hand a chapter url to the
    // video player, which then spins forever looking for a stream that does not
    // exist.
    if (playback.provider.opensReader || playback.isSerial) {
      if (playback.episodes.isEmpty) {
        unawaited(_onPlayFailed('detail.no_episodes'));
        return;
      }
      _openEpisodes(playback);
      return;
    }

    if (kDebugMode) {
      debugPrint(
        '[DETAIL] movie playback — type=${playback.type} '
        'playerSrc=${playback.playerSrc} '
        'sources=${playback.videoSources.length} '
        'ref=${playback.episodes.isNotEmpty ? playback.episodes.first.mediaRef : '-'}',
      );
    }

    final ref = playback.episodes.isNotEmpty
        ? playback.episodes.first.mediaRef
        : '';
    if (_needsResolve(playback) && ref.isNotEmpty) {
      unawaited(_resolveAndPlayMovie(playback, ref));
      return;
    }

    _playMovieDirect(playback);
  }

  /// Acts on a reason the source gave for not playing a title.
  ///
  /// [playback] is whatever payload is in hand, so the one recoverable case can
  /// recover: a serial's page resolved as a film has its episodes already, and
  /// the list is where they play from.
  void _onSourceNotice(SourceNotice notice, PlaybackEntity? playback) {
    if (notice == SourceNotice.isSeries &&
        playback != null &&
        playback.episodes.isNotEmpty) {
      _openEpisodes(playback);
      return;
    }
    if (kStoreEdition) {
      unawaited(_onPlayFailed('detail.no_playable_source'));
      return;
    }
    if (!notice.playable && _unplayable != notice) {
      setState(() => _unplayable = notice);
      _showPill.value = false;
    }
    unawaited(
      showSourceNoticeSheet(
        context,
        notice: notice,
        onFindOther: _onFindOtherSources,
      ),
    );
  }

  void _openEpisodes(PlaybackEntity playback) {
    final asked = _asked;
    _asked = null;
    // Asked again now that the list is known: a run that had ended may go on.
    var action = asked == null ? null : _mainAction;
    // "Continue · EP 12" must not start episode 1 when there is no 12.
    if (asked?.kind == MainActionKind.next &&
        action?.kind == MainActionKind.again) {
      action = null;
    }
    final resume = action?.kind == MainActionKind.resume;
    final linkEpisode = _linkEpisode;
    final linkPositionMs = _linkPositionMs;
    _linkEpisode = null;
    _linkPositionMs = null;
    _pushEpisodes(
      playback,
      resumeFromHistory: resume && linkEpisode == null,
      focusEpisode: _takeFocus(),
      playEpisode: linkEpisode ?? (resume ? null : action?.episode),
      playFromHistory: linkEpisode == null || widget.startFromHistory,
      startPositionMs: linkEpisode != null
          ? linkPositionMs
          : action?.kind == MainActionKind.again
          ? 0
          : null,
    );
  }

  void _pushEpisodes(
    PlaybackEntity playback, {
    bool resumeFromHistory = false,
    int? focusEpisode,
    int? playEpisode,
    bool playFromHistory = false,
    int? startPositionMs,
    int? season,
  }) {
    final opened = context.push<void>(
      '/episodes',
      extra: EpisodesArgs(
        title: widget.detail.title,
        year: widget.detail.year,
        contentUrl: playback.contentUrl.isNotEmpty
            ? playback.contentUrl
            : widget.detail.contentUrl,
        provider: playback.provider,
        thumbnail: widget.detail.thumbnail,
        episodes: playback.episodes,
        headers: playback.headers,
        page: playback.page,
        size: playback.size,
        total: playback.total,
        totalPages: playback.totalPages,
        resumeFromHistory: resumeFromHistory,
        offline: _episodesOffline,
        focusEpisode: focusEpisode,
        playEpisode: playEpisode,
        playFromHistory: playFromHistory,
        startPositionMs: startPositionMs,
        season: season,
      ),
    );
    // Episodes are ticked there without history hearing of it.
    unawaited(
      opened.then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  /// One of the episodes on the page itself.
  void _onStripPlay(EpisodeEntity episode) {
    final playback = _loaded;
    if (playback == null || _loadingEpisodes) return;
    unawaited(HapticFeedback.lightImpact());
    _clearPlayIntent();
    _pushEpisodes(playback, playEpisode: episode.episode);
  }

  /// A saved scene: played the way a link to it would be.
  void _onMomentPlay(Moment moment) {
    if (_loadingEpisodes) return;
    unawaited(HapticFeedback.lightImpact());
    _clearPlayIntent();
    _linkEpisode = moment.episode;
    _linkPositionMs = moment.positionMs;
    _onPrimaryAction();
  }

  void _onStripSeeAll(int? season) {
    final playback = _loaded;
    if (playback == null || _loadingEpisodes) return;
    _clearPlayIntent();
    _pushEpisodes(playback, season: season);
  }

  int? _takeFocus() {
    final focus = _focusOnOpen;
    _focusOnOpen = null;
    return focus;
  }

  /// The stream a movie should use: the provider's own pick, else the default
  /// accessible source, else any accessible one, else whatever exists.
  /// Which mirror this page plays and downloads.
  ///
  /// Was a hand-rolled walk — default first, then anything reachable, then
  /// `sources[0]` — which is the fifth place in this app that answered the same
  /// question its own way, and the one place that never looked at resolution.
  /// On a provider that marks no default and lists sources in page order, that
  /// is how a film with a 720p in the list downloaded as 360p.
  ///
  /// [SourceLadder] is that decision, already written and already tested.
  String? _pickMovieUrl(PlaybackEntity playback) {
    final direct = playback.playerSrc;
    if (direct != null && direct.isNotEmpty) return direct;

    final sources = playback.videoSources;
    if (sources.isEmpty) return null;
    final pick = SourceLadder(
      sources: sources,
      // No resolve directive is in hand here, so an embed page cannot be
      // sniffed — `isPlayable` drops iframes for exactly that reason.
      hasDirective: false,
    ).initialPick();
    return pick == null ? null : sources[pick].videoUrl;
  }

  Future<void> _playMovieDirect(PlaybackEntity playback) async {
    final movieUrl = _pickMovieUrl(playback);
    if (movieUrl == null || movieUrl.isEmpty) {
      unawaited(_playElsewhere('detail.no_playable_source'));
      return;
    }
    final resumePos = _startOr(_mainAction.at);
    if (!await confirmPlayerEngine(context) || !mounted) return;
    context.push(
      '/player',
      extra: PlayerArgs(
        title: widget.detail.title,
        year: widget.detail.year,
        provider: playback.provider,
        headers: playback.headers,
        contentUrl: widget.detail.contentUrl,
        thumbnail: widget.detail.thumbnail,
        movieUrl: movieUrl,
        mediaRef: playback.episodes.isNotEmpty
            ? playback.episodes.first.mediaRef
            : null,
        type: playback.type,
        videoSources: playback.videoSources,
        resumePosition: resumePos,
        thumbnails: playback.thumbnails,
      ),
    );
  }

  Future<void> _playResolvedMovie(
    PlaybackEntity playback,
    String ref,
    MediaResolveEntity media,
  ) async {
    final resumePos = _startOr(_mainAction.at);
    if (!await confirmPlayerEngine(context) || !mounted) return;
    context.push(
      '/player',
      extra: PlayerArgs(
        title: widget.detail.title,
        year: widget.detail.year,
        provider: playback.provider,
        headers: media.headers,
        contentUrl: widget.detail.contentUrl,
        thumbnail: widget.detail.thumbnail,
        movieUrl: media.videoUrl,
        mediaRef: ref,
        type: media.type,
        live: media.live,
        // Without this the player has no directive, so a source whose url
        // is an embed page never gets sniffed and ExoPlayer is handed HTML.
        extractor: media.extractor,
        videoSources: media.videoSources,
        resumePosition: resumePos,
        thumbnails: media.thumbnails,
      ),
    );
  }

  Future<void> _resolveAndPlayMovie(PlaybackEntity playback, String ref) async {
    final prepared = getIt<PreparedStream>();
    if (prepared.isReady(provider: playback.provider, ref: ref)) {
      final media = await prepared.take(provider: playback.provider, ref: ref);
      if (!mounted) return;
      if (media != null) return _playResolvedMovie(playback, ref, media);
    }

    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      // A card, not a bare spinner over the page. The unwrapped version drew
      // the indicator and the word Cancel straight onto the hero image, with
      // nothing behind them and nothing saying what was being waited for —
      // white text over a bright poster, floating at whatever width the column
      // happened to take.
      builder: (dctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        contentPadding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 16),
            Flexible(
              child: Text(
                'player.extracting_media'.tr(),
                style: TextStyle(color: AppColors.textPrimary, fontSize: 15),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(),
            child: Text(
              'general.cancel'.tr(),
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
        ],
      ),
    ).whenComplete(() => dialogOpen = false);

    final ahead = await prepared.take(provider: playback.provider, ref: ref);
    final result = ahead != null
        ? Success(ahead)
        : await getIt<ResolveMediaUseCase>()(
            ref: ref,
            provider: playback.provider,
          );
    if (!mounted) return;
    if (!dialogOpen) return;
    Navigator.of(context, rootNavigator: true).pop();

    switch (result) {
      case Success(:final value):
        if (value.videoUrl.isEmpty) {
          _playMovieDirect(playback);
          return;
        }
        await _playResolvedMovie(playback, ref, value);
      case Failure(:final error):
        // A resolve that failed for a reason the source named is not an error
        // to flash past in a snackbar: it is a fact about this title on this
        // source, and it decides what the page offers from here on.
        if (error is SourceNoticeException) {
          _onSourceNotice(error.notice, playback);
          return;
        }
        if (error is ExternalLinksException) {
          unawaited(
            showExternalLinksSheet(
              context,
              found: error,
              onFindOther: _onFindOtherSources,
            ),
          );
          return;
        }
        unawaited(
          _playElsewhere(error.toString().replaceFirst('Exception: ', '')),
        );
    }
  }

  /// Pull to refresh. Every other content page in the app has it, and a title
  /// is the page most likely to be stale: a source adds an episode, a score
  /// moves, a stream dies. Leaving someone to go back and come in again was
  /// the only way to ask for the current record.
  ///
  /// The reload is `silent`, so the title stays on screen while it runs and
  /// the spinner alone says that something is happening. Resolved when the
  /// bloc answers either way — a failure is said in a line, over the page as it
  /// was — or after twenty seconds, so a request that never comes back
  /// cannot leave the indicator turning for the rest of the session.
  Future<void> _refresh() async {
    final bloc = context.read<DetailBloc>();
    widget.onReload(silent: true);
    await bloc.stream
        .firstWhere(
          (s) => s is DetailError || (s is DetailLoaded && !s.resolving),
          orElse: () => bloc.state,
        )
        .timeout(const Duration(seconds: 20), onTimeout: () => bloc.state);
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    const toolbarHeight = kToolbarHeight;

    // The header's VISIBLE height — one definition, shared with both
    // skeletons. When they disagreed, the header jumped the moment the
    // response landed: right after the poster had finished flying into it,
    // which is the worst possible moment for it to move.
    final poster = [
      widget.detail.thumbnail,
      widget.previewPoster,
    ].firstWhere((url) => url != null && url.isNotEmpty, orElse: () => null);
    final heroHeight = detailHeroHeight(context, poster: poster != null);

    _collapseRange = heroHeight - topPad - toolbarHeight;

    final detail = widget.detail;

    return MultiBlocListener(
      listeners: [
        BlocListener<EpisodesBloc, EpisodesState>(
          listenWhen: (prev, curr) => prev.runtimeType != curr.runtimeType,
          listener: (context, state) {
            if (state is EpisodesLoaded) {
              _episodesOffline = state.offline;
              setState(() {
                _loaded = state.playback;
                _preparing = false;
              });
              switch (_after) {
                case _AfterLoad.play:
                  _handlePlayback(state.playback);
                case _AfterLoad.download:
                  _handleDownload(state.playback);
                case _AfterLoad.party:
                  unawaited(_startParty(state.playback));
              }
              context.read<EpisodesBloc>().add(const EpisodesReset());
            } else if (state is EpisodesError) {
              setState(() => _preparing = false);
              unawaited(_onPlayFailed(state.message));
              context.read<EpisodesBloc>().add(const EpisodesReset());
            }
          },
        ),
        BlocListener<EpisodesBloc, EpisodesState>(
          listenWhen: (_, curr) =>
              curr is EpisodesInitial && (curr.prepared != null || curr.failed),
          listener: (_, state) => _onPrepared(state as EpisodesInitial),
        ),
        BlocListener<FavoriteBloc, FavoriteState>(
          listenWhen: (prev, curr) {
            if (prev is FavoriteReady && curr is FavoriteReady) {
              return prev.toggles != curr.toggles;
            }
            return false;
          },
          listener: (context, state) {
            if (state is FavoriteReady) {
              _showSnack(
                state.isInList
                    ? 'detail.added_to_my_list'.tr()
                    : 'detail.removed_from_my_list'.tr(),
              );
            }
          },
        ),
      ],
      child: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _refresh,
            // Clear of the collapsed app bar, which is pinned over the top of
            // the list and would otherwise cover the spinner.
            edgeOffset: toolbarHeight + topPad,
            color: AppColors.primary,
            backgroundColor: const Color(0xFF1A1A1A),
            child: CustomScrollView(
              controller: _scrollController,
              // Always scrollable, so the pull works on a title whose content
              // is shorter than the screen — a source with no description and
              // one episode.
              physics: const AlwaysScrollableScrollPhysics(
                parent: ClampingScrollPhysics(),
              ),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _HeroHeader(
                    height: heroHeight,
                    folded: toolbarHeight + topPad,
                    // A quarter of the scroll, by layout alone: the header is
                    // built once and dissolves into the page under a scrim.
                    child: _HeroSpace(
                      height: heroHeight,
                      collapse: _collapse,
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _heroActive,
                        builder: (_, heroActive, _) => DetailHeroBackground(
                          thumbnail: poster,
                          preview: widget.previewPoster,
                          banner: detail.banner ?? widget.previewBanner,
                          title: detail.title,
                          heroTag: heroActive ? widget.heroTag : null,
                          trailerQuery: kStoreEdition || widget.offline
                              ? null
                              : detail.trailerQuery,
                          // Scrolled away there is nothing to preview, and a
                          // video nobody can see is battery spent on nothing.
                          trailerActive: heroActive,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_release != null)
                  SliverToBoxAdapter(
                    child: ReleaseCallout(
                      entry: _release!,
                      onOpen: _openRelease,
                      onDismiss: () => setState(() {
                        _release = null;
                        _calloutDismissed = true;
                      }),
                    ),
                  ),
                _Section(
                  child: DetailGlow(
                    thumbnail: poster,
                    child: DetailContentHeader(
                      detail: detail,
                      onPrimaryAction: _onPlayTap,
                      onBrowseEpisodes: _onBrowseEpisodes,
                      onDownload: _onDownloadAction,
                      preparingDownload: _preparingDownload,
                      onCancelDownload: _cancelDownload,
                      playButtonKey: _bodyPlayKey,
                      via: widget.via,
                      resolvingSource: widget.resolvingSource,
                      onChangeSource: kStoreEdition || widget.via == null
                          ? null
                          : _onFindOtherSources,
                      onFindSource: _onFindOtherSources,
                      onSave: _openSaveSheet,
                      miss: widget.miss,
                      onRetrySearch: () => widget.onReload(silent: true),
                      filedAs: widget.filedAs,
                      aliases: widget.aliases,
                      unplayable: _unplayable,
                      run: _run,
                    ),
                  ),
                ),
                if (widget.offline)
                  SliverToBoxAdapter(
                    child: OfflineCopyBanner(
                      message: 'detail.offline_copy_desc'.tr(),
                      onRetry: widget.onReload,
                    ),
                  ),
                _Section(
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: _showsStrip
                        ? DetailEpisodeStrip(
                            playback: _loaded,
                            contentUrl: detail.contentUrl,
                            provider: detail.provider,
                            current: () => _mainAction.episode,
                            seasons: detail.seasons,
                            picture: detail.banner ?? widget.previewBanner,
                            poster: poster,
                            onPlay: _onStripPlay,
                            onSeeAll: _onStripSeeAll,
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                ),
                if (!detail.provider.opensReader)
                  _Section(
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: TitleMoments(
                        urls: {detail.contentUrl, ...widget.aliases},
                        onPlay: _onMomentPlay,
                      ),
                    ),
                  ),
                _Section(
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: _isFinished
                        ? DetailNextTitle(query: RelationsQuery.of(detail))
                        : const SizedBox(width: double.infinity),
                  ),
                ),
                // Sponsor/CMS banner (detail_top placement). Opt-in: self-collapses
                // to nothing unless an admin creates a detail_top banner. Guest-safe.
                if (!kStoreEdition)
                  const SliverToBoxAdapter(
                    child: BannersCarousel(
                      placement: BannerPlacement.detailTop,
                      padding: EdgeInsets.fromLTRB(16, 4, 16, 14),
                    ),
                  ),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: DetailTabStrip(
                    stripKey: _tabStripKey,
                    pinned: _stripPinned,
                    backdrop: _barBackdrop,
                    tabBar: AppTabBar(
                      labels: _tabs.map(_tabLabel).toList(),
                      // Detail owns the controller: the horizontal swipe at
                      // _onSwipeEnd drives it directly, and a strip that built
                      // its own would stop following the pages.
                      controller: _tabController,
                      // onChanged left null so it does not fire alongside
                      // _onTabChanged, which is already listening to the
                      // controller.
                      showDivider: false,
                      capsule: true,
                      background: Colors.transparent,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.only(
                    top: 4,
                    bottom: MediaQuery.paddingOf(context).bottom + 32,
                  ),
                  sliver: _Section(
                    child: RawGestureDetector(
                      behavior: HitTestBehavior.opaque,
                      gestures: {
                        _TabSwipeRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              _TabSwipeRecognizer
                            >(
                              () => _TabSwipeRecognizer(
                                debugOwner: this,
                                declines: _onBackEdge,
                              ),
                              (r) => r
                                ..onStart = _onSwipeStart
                                ..onUpdate = _onSwipeUpdate
                                ..onEnd = _onSwipeEnd,
                            ),
                      },
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          // DetailTabStrip.height, not kTextTabBarHeight: the
                          // strip above this pane is 49pt, and borrowing the
                          // framework's 48 made every pane a point too tall.
                          // The 36 is this sliver's own padding (4 above) plus
                          // the gap the page keeps under the last pane.
                          minHeight:
                              (MediaQuery.sizeOf(context).height -
                                      topPad -
                                      toolbarHeight -
                                      DetailTabStrip.height -
                                      MediaQuery.paddingOf(context).bottom -
                                      36)
                                  .clamp(0.0, double.infinity),
                        ),
                        child: DetailTabPanes(
                          controller: _tabController,
                          tabs: _tabs,
                          paneBuilder: (_, tab) => _buildTabPane(detail, tab),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Under the top bar on purpose. See [_PlaybackLoadingOverlay].
          BlocBuilder<EpisodesBloc, EpisodesState>(
            buildWhen: (a, b) =>
                (a is EpisodesLoading) != (b is EpisodesLoading),
            builder: (context, state) {
              if (state is! EpisodesLoading) return const SizedBox.shrink();
              return _PlaybackLoadingOverlay(onCancel: _cancelPlaybackLoad);
            },
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: BlocBuilder<FavoriteBloc, FavoriteState>(
              buildWhen: (a, b) {
                if (a is FavoriteReady && b is FavoriteReady) {
                  return a.isInList != b.isInList || a.inPrivate != b.inPrivate;
                }
                return a.runtimeType != b.runtimeType;
              },
              builder: (context, favState) {
                final isInList = favState is FavoriteReady && favState.isInList;
                final inPrivate =
                    favState is FavoriteReady && favState.inPrivate;
                final showListAction = favState is FavoriteReady;
                return ValueListenableBuilder<bool>(
                  valueListenable: _showPill,
                  builder: (_, showPill, _) =>
                      BlocBuilder<EpisodesBloc, EpisodesState>(
                        buildWhen: (a, b) =>
                            (a is EpisodesLoading) != (b is EpisodesLoading),
                        builder: (context, state) => _AnimatedTopBar(
                          collapse: _collapse,
                          stripPinned: _stripPinned,
                          backdrop: _barBackdrop,
                          showPill: showPill,
                          title: detail.title,
                          mainAction: () => _mainAction,
                          isInList: isInList,
                          inPrivate: inPrivate,
                          isLoading: state is EpisodesLoading,
                          showListAction: showListAction,
                          onBack: _goBack,
                          onPrimaryAction: _onPlayTap,
                          onSave: _openSaveSheet,
                          onMoveToPrivate: _onMoveToPrivate,
                          onPrivateActions: _showPrivateActions,
                          moreButtonKey: _moreButtonKey,
                          onMore: _showMoreMenu,
                        ),
                      ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The tab pane's horizontal drag, minus the band the route's back gesture
/// needs. See `_DetailViewState._backEdgeBand` for why that band exists.
class _TabSwipeRecognizer extends HorizontalDragGestureRecognizer {
  _TabSwipeRecognizer({required this.declines, super.debugOwner});

  /// True for a touch-down this recognizer must not compete for.
  final bool Function(Offset globalPosition) declines;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    // Never entering the arena, rather than entering it and ignoring the
    // drag: an ancestor recognizer can only win what no descendant claimed.
    if (declines(event.position)) return;
    super.addAllowedPointer(event);
  }
}

/// What stands over the page while the episode list is being fetched.
///
/// Two things were wrong with the bare spinner this replaces. It was a
/// `ColoredBox`, which is opaque to a hit test, and it was the LAST child of
/// the page's root Stack — so for as long as a slow source took to answer, the
/// back arrow, the three-dot menu, Save, Play and every tab stopped
/// responding, and the only way off the page was the system back gesture. It
/// is now drawn below the top bar, which leaves that bar reachable;
/// `_onPrimaryAction` already returns early while `EpisodesBloc` is loading,
/// so a tap that lands on Play cannot start a second fetch.
///
/// The other half is that it said nothing. The same wait, when it happens one
/// step later in `_resolveAndPlayMovie`, has always been a card with the word
/// for what is being waited for and a Cancel; this is the same wait, so it is
/// the same card.
class _PlaybackLoadingOverlay extends StatelessWidget {
  const _PlaybackLoadingOverlay({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.35),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 32),
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          'player.extracting_media'.tr(),
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                TextButton(
                  onPressed: onCancel,
                  child: Text(
                    'general.cancel'.tr(),
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedTopBar extends StatelessWidget {
  const _AnimatedTopBar({
    required this.collapse,
    required this.stripPinned,
    required this.backdrop,
    required this.showPill,
    required this.title,
    required this.mainAction,
    required this.isInList,
    required this.inPrivate,
    required this.isLoading,
    required this.showListAction,
    required this.moreButtonKey,
    required this.onBack,
    required this.onPrimaryAction,
    required this.onSave,
    required this.onMoveToPrivate,
    required this.onPrivateActions,
    required this.onMore,
  });

  final ValueListenable<double> collapse;
  final ValueListenable<bool> stripPinned;
  final BackdropKey backdrop;
  final bool showPill;
  final String title;

  /// What Play would do, for the pill.
  final MainAction Function() mainAction;
  final bool isInList;
  final bool inPrivate;
  final bool isLoading;
  final bool showListAction;
  final GlobalKey moreButtonKey;
  final VoidCallback onBack;
  final VoidCallback onPrimaryAction;
  final VoidCallback onSave;
  final VoidCallback onMoveToPrivate;
  final VoidCallback onPrivateActions;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;

    return Stack(
      children: [
        RepaintBoundary(
          child: ValueListenableBuilder<double>(
            valueListenable: collapse,
            builder: (_, c, _) => DetailBarGlass(
              height: topPad + kToolbarHeight,
              visibility: Curves.easeIn.transform(c.clamp(0.0, 1.0)),
              stripPinned: stripPinned,
              backdrop: backdrop,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: topPad + _barInset, left: 8, right: 8),
          child: SizedBox(
            height: kToolbarHeight - 12,
            child: Row(
              children: [
                _CircleIconButton(
                  icon: Icons.arrow_back_ios_new_rounded,
                  onTap: onBack,
                  semanticLabel: 'general.back'.tr(),
                  onBar: collapse,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: RepaintBoundary(
                    child: _BarTitle(title: title, collapse: collapse),
                  ),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.25, 0),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: showPill
                      ? Padding(
                          key: const ValueKey('pill'),
                          padding: const EdgeInsetsDirectional.only(
                            start: 10,
                            end: 8,
                          ),
                          child: _ActionPill(
                            onTap: onPrimaryAction,
                            isLoading: isLoading,
                            action: mainAction,
                          ),
                        )
                      : const SizedBox(key: ValueKey('no-pill'), width: 0),
                ),
                if (showListAction) ...[
                  _CircleIconButton(
                    icon: inPrivate
                        ? Icons.lock_rounded
                        : isInList
                        ? Icons.check_rounded
                        : Icons.add_rounded,
                    iconColor: inPrivate ? AppColors.rating : Colors.white,
                    // The icon has three states and the label follows it —
                    // "Add to list" announced on a button that would in fact
                    // remove it is worse than no label.
                    // One label, because the tap now opens the lists
                    // rather than committing to one of them. It used to
                    // announce "Remove from My List" on a button that, after
                    // the sheet, might do nothing of the sort.
                    semanticLabel: inPrivate
                        ? 'detail.in_private_list'.tr()
                        : 'detail.save_action'.tr(),
                    onTap: inPrivate ? onPrivateActions : onSave,
                    onLongPress: inPrivate ? null : onMoveToPrivate,
                    onBar: collapse,
                  ),
                  const SizedBox(width: 8),
                ],
                _CircleIconButton(
                  key: moreButtonKey,
                  icon: Icons.more_vert_rounded,
                  onTap: onMore,
                  semanticLabel: 'detail.more_options'.tr(),
                  onBar: collapse,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The header's round button, at the app's one geometry.
///
/// Kept as a named wrapper only because two call sites attach a GlobalKey to
/// it — the more-menu's popup anchor and the private-list showcase target —
/// and those keys have to ride a widget this file owns.
class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
    this.onLongPress,
    this.iconColor = Colors.white,
    this.onBar,
  });
  final ValueListenable<double>? onBar;
  final IconData icon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color iconColor;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => DetailCircleButton(
    icon: icon,
    onTap: onTap,
    onLongPress: onLongPress,
    iconColor: iconColor,
    semanticLabel: semanticLabel,
    onBar: onBar,
  );
}

/// The film's name in the bar: it comes up from under the bar's foot as the
/// name on the artwork leaves.
class _BarTitle extends StatelessWidget {
  const _BarTitle({required this.title, required this.collapse});

  final String title;
  final ValueListenable<double> collapse;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: collapse,
    builder: (_, c, _) {
      final t = Curves.easeOut.transform(((c - 0.6) / 0.4).clamp(0.0, 1.0));
      // Clear or not, a screen reader would say it, right after the name on
      // the artwork.
      return ExcludeSemantics(
        excluding: t == 0,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - t)),
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // Alpha in the colour: one line of text needs no layer.
            style: TextStyle(
              color: AppColors.textPrimary.withValues(alpha: t),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    },
  );
}

/// A part of the page with a picture of its own, so a scroll moves it instead
/// of painting it again.
class _Section extends StatelessWidget {
  const _Section({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      SliverToBoxAdapter(child: RepaintBoundary(child: child));
}

/// The artwork's room, folding to the height of the bar.
///
/// Not a [SliverAppBar]: that builds a whole empty bar again on every frame.
class _HeroHeader extends SliverPersistentHeaderDelegate {
  const _HeroHeader({
    required this.height,
    required this.folded,
    required this.child,
  });

  final double height;
  final double folded;
  final Widget child;

  @override
  double get maxExtent => height;

  @override
  double get minExtent => folded;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) => child;

  @override
  bool shouldRebuild(_HeroHeader old) =>
      height != old.height || folded != old.folded || child != old.child;
}

/// The room of the collapsing header: [child] keeps its full [height], slides
/// up under the bar at a quarter of the page's speed and dissolves into the
/// page, its foot first.
class _HeroSpace extends StatelessWidget {
  const _HeroSpace({
    required this.height,
    required this.collapse,
    required this.child,
  });

  final double height;
  final ValueListenable<double> collapse;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final page = AppColors.background;
    // The room is kept when nothing is drawn in it.
    return SizedBox.expand(
      child: ClipRect(
        child: ValueListenableBuilder<double>(
          valueListenable: collapse,
          child: OverflowBox(
            alignment: const Alignment(0, -0.5),
            minHeight: height,
            maxHeight: height,
            child: RepaintBoundary(child: child),
          ),
          // Folded it is not drawn at all: the bar's glass is over the page
          // passing under it, not over what is left of the artwork.
          builder: (_, c, child) => Offstage(
            offstage: c >= 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child!,
                if (c > 0)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            page.withValues(alpha: c),
                            page.withValues(alpha: c),
                            page.withValues(alpha: (c * 5).clamp(0.0, 1.0)),
                          ],
                          stops: const [0, 0.35, 1],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.onTap,
    required this.isLoading,
    required this.action,
  });
  final VoidCallback onTap;
  final bool isLoading;

  /// The pill mirrors the main button, also after coming back from the player.
  final MainAction Function() action;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: getIt<HistoryService>().revision,
    builder: (context, _) => _build(action()),
  );

  /// The icon alone: the words are on the button it stands in for, and here
  /// they left the film's name three letters.
  Widget _build(MainAction action) => Semantics(
    button: true,
    enabled: !isLoading,
    label: action.label,
    child: Tooltip(
      message: action.label,
      excludeFromSemantics: true,
      child: SizedBox.square(
        dimension: DetailCircleButton.size,
        child: Material(
          color: Colors.white,
          shape: const CircleBorder(),
          child: InkWell(
            mouseCursor: clickCursor,
            customBorder: const CircleBorder(),
            focusColor: Colors.black.withValues(alpha: 0.24),
            onTap: isLoading ? null : onTap,
            child: Center(
              child: isLoading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.black,
                      ),
                    )
                  : Icon(
                      action.icon,
                      size: action.reader ? 20 : 26,
                      color: Colors.black,
                    ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The page while it loads. After a while it says what it is waiting for.
class _LoadingPreview extends StatefulWidget {
  const _LoadingPreview({
    required this.preview,
    required this.source,
    required this.onFindOther,
    this.heroTag,
  });

  final MovieEntity preview;
  final String? heroTag;
  final String Function() source;
  final VoidCallback? onFindOther;

  static const Duration patience = Duration(seconds: 8);

  @override
  State<_LoadingPreview> createState() => _LoadingPreviewState();
}

class _LoadingPreviewState extends State<_LoadingPreview> {
  late final Timer _slow;
  String? _source;

  @override
  void initState() {
    super.initState();
    _slow = Timer(_LoadingPreview.patience, () {
      setState(() => _source = widget.source());
    });
  }

  @override
  void dispose() {
    _slow.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = _source;
    return DetailPreviewSkeleton(
      preview: widget.preview,
      heroTag: widget.heroTag,
      waiting: source == null || widget.preview.title.trim().isEmpty
          ? null
          : DetailWaitingLine(source: source, onFindOther: widget.onFindOther),
    );
  }
}

class _BackOnlyBar extends StatelessWidget {
  const _BackOnlyBar({required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    // Directional, not `left`: the loaded page's back button sits inside a
    // directional row and mirrors in RTL, so a hard left here moved the one
    // control on screen across the whole load.
    return PositionedDirectional(
      top: topPad + _barInset,
      start: 8,
      // The same button the loaded page shows. This is the one control on
      // screen across the whole load, so any difference between the two is a
      // jump in the thing the eye is already resting on.
      child: DetailCircleButton(
        icon: Icons.arrow_back_ios_new_rounded,
        onTap: onBack,
        semanticLabel: 'general.back'.tr(),
      ),
    );
  }
}

/// The back affordance on the detail error screen. On Android TV this is the
/// only way off a failed page other than the system BACK key, so it must be a
/// focus stop; a bare GestureDetector could never be reached by the D-pad.
class _ErrorBackButton extends StatelessWidget {
  const _ErrorBackButton({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    if (isTvPlatform) {
      return TvFocusable(
        onPressed: onBack,
        borderRadius: DetailCircleButton.size / 2,
        autofocus: true,
        child: Container(
          width: DetailCircleButton.size,
          height: DetailCircleButton.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.surfaceVariant,
          ),
          child: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: AppColors.textPrimary,
            size: 17,
          ),
        ),
      );
    }
    return DetailCircleButton(
      icon: Icons.arrow_back_ios_new_rounded,
      onTap: onBack,
      semanticLabel: 'general.back'.tr(),
      onBar: const AlwaysStoppedAnimation(1),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
    required this.onBack,
    this.title = '',
    this.poster,
    this.onFindOther,
    this.onSolveCloudflare,
    this.provider,
    this.content,
  });

  /// What the caller knew of the title: which one it was that did not load.
  final String title;
  final String? poster;

  /// For a support request about this title, if the viewer writes one.
  final String? provider;
  final String? content;

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onBack;
  final VoidCallback? onFindOther;
  final Future<void> Function()? onSolveCloudflare;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final poster = this.poster ?? '';
    return Padding(
      padding: EdgeInsets.only(top: topPad + _barInset),
      child: Column(
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: _ErrorBackButton(onBack: onBack),
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(32, 12, 32, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (poster.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: CachedNetworkImage(
                            imageUrl: poster,
                            httpHeaders: posterImageHeaders(poster),
                            memCacheWidth: decodeWidthFor(
                              112,
                              MediaQuery.devicePixelRatioOf(context),
                            ),
                            width: 112,
                            height: 168,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => const _ErrorIcon(),
                          ),
                        )
                      else
                        const _ErrorIcon(),
                      const SizedBox(height: 16),
                      if (title.isNotEmpty) ...[
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        // Provider errors can be paragraphs long.
                        maxLines: 6,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: onRetry,
                        style: detailMainButton(),
                        child: Text('general.retry'.tr()),
                      ),
                      if (onSolveCloudflare != null) ...[
                        const SizedBox(height: 12),
                        _button(
                          icon: Icons.shield_outlined,
                          label: 'cloudflare.solve'.tr(),
                          onPressed: onSolveCloudflare,
                        ),
                      ],
                      if (onFindOther != null) ...[
                        const SizedBox(height: 12),
                        _button(
                          icon: Icons.travel_explore_rounded,
                          label: 'detail.find_other_sources'.tr(),
                          onPressed: onFindOther,
                        ),
                      ],
                      const SizedBox(height: 8),
                      SupportSuggestion(
                        screen: 'detail',
                        category: SupportCategory.content,
                        provider: provider,
                        content: content,
                        error: message,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _button({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) => OutlinedButton.icon(
    onPressed: onPressed,
    style: detailQuietButton(),
    icon: Icon(icon, size: 20),
    label: Text(label),
  );
}

class _ErrorIcon extends StatelessWidget {
  const _ErrorIcon();

  @override
  Widget build(BuildContext context) => const Icon(
    Icons.error_outline_rounded,
    color: AppColors.textHint,
    size: 52,
  );
}

/// What an episode list was asked for.
enum _AfterLoad { play, download, party }

enum _AfterFailure { retry, solve, findOther }

/// The title and the reason, over what can be done about it.
class _FailureHeader extends StatelessWidget {
  const _FailureHeader({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}
