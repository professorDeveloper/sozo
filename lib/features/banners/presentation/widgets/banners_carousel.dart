import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/page_dots.dart';
import 'package:soplay/core/widgets/tinted_card.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/banners/presentation/bloc/banners_bloc.dart';
import 'package:soplay/features/banners/presentation/open_banner.dart';

/// The adverts of one placement: a card in the page, one at a time.
///
/// Nothing is drawn until a picture has arrived, so a placement with no
/// adverts, a request that failed and a picture that would not load all look
/// the same: like nothing. The card then grows into the page.
class BannersCarousel extends StatelessWidget {
  const BannersCarousel({
    super.key,
    required this.placement,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
  });

  final String placement;

  /// Around the card, and only while there is one.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => getIt<BannersBloc>()..add(BannersLoad(placement)),
    child: BlocBuilder<BannersBloc, BannersState>(
      builder: (context, state) =>
          BannerCards(items: state.items, padding: padding),
    ),
  );
}

/// An advert whose picture is in memory, and how wide that picture is.
typedef _Ready = ({BannerItem item, ImageProvider picture, double ratio});

class BannerCards extends StatefulWidget {
  const BannerCards({super.key, required this.items, required this.padding});

  final List<BannerItem> items;
  final EdgeInsets padding;

  /// Closed by the viewer; back the next time the app starts.
  @visibleForTesting
  static final Set<String> closed = {};

  /// A test's pictures in place of the network's.
  @visibleForTesting
  static ImageProvider Function(BannerItem item)? debugPicture;

  static const double maxWidth = 560;

  /// How long one advert stands before the next takes its place.
  static const Duration turn = Duration(seconds: 7);

  /// Half of the card, for this long, is one that was seen.
  static const Duration seenAfter = Duration(seconds: 1);

  @override
  State<BannerCards> createState() => _BannerCardsState();
}

class _BannerCardsState extends State<BannerCards> {
  final Map<String, _Ready> _ready = {};
  final Set<String> _asked = {};
  final Set<String> _counted = {};
  final List<VoidCallback> _letGo = [];
  final GlobalKey _slot = GlobalKey();

  /// In the page. Held back while the slot is above the screen: growing
  /// there would push what is being read down.
  bool _placed = false;
  String? _current;
  double _width = 0;

  ScrollPosition? _scroll;
  Timer? _seen;
  Timer? _turn;
  bool _checking = false;

  List<_Ready> get _shown => [
    for (final item in widget.items)
      if (!BannerCards.closed.contains(item.id)) ?_ready[item.id],
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_check);
      _scroll = scroll?..addListener(_check);
    }
    _load();
  }

  @override
  void didUpdateWidget(BannerCards old) {
    super.didUpdateWidget(old);
    _load();
  }

  @override
  void dispose() {
    _scroll?.removeListener(_check);
    _seen?.cancel();
    _turn?.cancel();
    for (final done in _letGo) {
      done();
    }
    super.dispose();
  }

  void _load() {
    // Adverts are uploaded as print artwork, 3508 by 2480 the last one: it is
    // decoded no wider than the card.
    final screen = MediaQuery.sizeOf(context).width;
    final width =
        (math.min(screen, BannerCards.maxWidth) *
                MediaQuery.devicePixelRatioOf(context))
            .round();
    for (final item in widget.items) {
      if (item.imageUrl.isEmpty || !_asked.add(item.id)) continue;
      final picture =
          BannerCards.debugPicture?.call(item) ??
          ResizeImage.resizeIfNeeded(
            width,
            null,
            CachedNetworkImageProvider(
              item.imageUrl,
              headers: posterImageHeaders(item.imageUrl),
            ),
          );
      final stream = picture.resolve(createLocalImageConfiguration(context));
      final listener = ImageStreamListener(
        (info, _) {
          final ratio = info.image.width / info.image.height;
          info.dispose();
          if (!mounted || _ready.containsKey(item.id)) return;
          setState(
            () =>
                _ready[item.id] = (item: item, picture: picture, ratio: ratio),
          );
          _check();
        },
        // An advert without its picture is not shown at all.
        onError: (_, _) {},
      );
      stream.addListener(listener);
      _letGo.add(() => stream.removeListener(listener));
    }
  }

  /// Looks, once the frame is laid out, at where the card stands.
  void _check() {
    if (_checking) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (mounted) _look();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _look() {
    final shown = _shown;
    if (shown.isEmpty) return;
    if (!_placed) {
      final box = _slot.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) return;
      if (box.localToGlobal(Offset.zero).dy < 0) return;
      setState(() => _placed = true);
      _check();
      return;
    }
    final now = _showing(shown).item.id;
    if (_onScreen) {
      if (!_counted.contains(now)) {
        _seen ??= Timer(BannerCards.seenAfter, () {
          _seen = null;
          if (!mounted || !_onScreen) return;
          final id = _shown.isEmpty ? null : _showing(_shown).item.id;
          if (id != null && _counted.add(id)) {
            context.read<BannersBloc>().add(BannersView(id));
          }
        });
      }
    } else {
      _seen?.cancel();
      _seen = null;
    }
    if (shown.length > 1) {
      _turn ??= Timer.periodic(BannerCards.turn, (_) => _advance());
    }
  }

  /// At least half of the card can be seen.
  bool get _onScreen {
    if (!TickerMode.valuesOf(context).enabled) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final box = _slot.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || box.size.isEmpty) return false;
    final top = box.localToGlobal(Offset.zero).dy;
    final screen = MediaQuery.sizeOf(context).height;
    final visible =
        math.min(top + box.size.height, screen) - math.max(top, 0.0);
    return visible >= box.size.height / 2;
  }

  _Ready _showing(List<_Ready> shown) =>
      shown.firstWhere((r) => r.item.id == _current, orElse: () => shown.first);

  void _advance() {
    if (!mounted || !_onScreen) return;
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return;
    }
    _step(1);
  }

  void _step(int by) {
    final shown = _shown;
    if (shown.length < 2) return;
    final at = shown.indexOf(_showing(shown));
    setState(() => _current = shown[(at + by) % shown.length].item.id);
    _seen?.cancel();
    _seen = null;
    _check();
  }

  void _swiped(DragEndDetails d) {
    final speed = d.primaryVelocity ?? 0;
    if (speed.abs() < 120) return;
    final forward =
        (speed < 0) == (Directionality.of(context) == TextDirection.ltr);
    _turn?.cancel();
    _turn = null;
    _step(forward ? 1 : -1);
  }

  void _close(BannerItem item) {
    setState(() => BannerCards.closed.add(item.id));
    _seen?.cancel();
    _seen = null;
    _check();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final shown = _placed ? _shown : const <_Ready>[];
    // Built before there is a card, so it has nothing to grow from but
    // nothing.
    return AnimatedSize(
      key: _slot,
      duration: still ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      // It had no height to be seen by until now.
      onEnd: _check,
      child: shown.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(padding: widget.padding, child: _cards(shown, still)),
    );
  }

  Widget _cards(List<_Ready> shown, bool still) {
    final now = _showing(shown);
    return Align(
      alignment: AlignmentDirectional.topStart,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: BannerCards.maxWidth),
        child: LayoutBuilder(
          builder: (context, box) {
            _width = box.maxWidth;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onHorizontalDragEnd: shown.length > 1 ? _swiped : null,
                  // All of them laid out, the tallest giving the height, so
                  // the page stands still when one takes over from another.
                  child: IntrinsicHeight(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        for (final r in shown)
                          _turnOf(r, on: r == now, still: still),
                      ],
                    ),
                  ),
                ),
                if (shown.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: ExcludeSemantics(
                      child: PageDots(
                        count: shown.length,
                        index: shown.indexOf(now),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _turnOf(_Ready r, {required bool on, required bool still}) =>
      IgnorePointer(
        key: ValueKey(r.item.id),
        ignoring: !on,
        child: ExcludeFocus(
          excluding: !on,
          child: ExcludeSemantics(
            excluding: !on,
            child: AnimatedOpacity(
              opacity: on ? 1 : 0,
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 320),
              child: _BannerCard(
                ready: r,
                width: _width,
                onTap: bannerLink(r.item) == null
                    ? null
                    : () => openBanner(context, r.item),
                onClose: () => _close(r.item),
              ),
            ),
          ),
        ),
      );
}

/// One advert. Wide artwork runs across the card with the words under it;
/// anything taller stands whole beside them, because cropping it to a strip
/// cut the advert's own words out and left it looking like another film.
class _BannerCard extends StatelessWidget {
  const _BannerCard({
    required this.ready,
    required this.width,
    required this.onTap,
    required this.onClose,
  });

  final _Ready ready;
  final double width;
  final VoidCallback? onTap;
  final VoidCallback onClose;

  /// From here on the picture is a strip and gets the whole width.
  static const double _wide = 1.9;

  @override
  Widget build(BuildContext context) {
    final item = ready.item;
    final wide = ready.ratio >= _wide;
    final card = TintedCard(
      imageUrl: item.imageUrl,
      child: wide ? _across(context) : _beside(context),
    );
    final tap = onTap;
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          container: true,
          button: tap != null,
          onTap: tap,
          label: ['home.ad'.tr(), item.title, ?item.subtitle].join('. '),
          child: ExcludeSemantics(
            child: tap == null
                ? card
                : HoverTap(
                    onTap: tap,
                    haptic: true,
                    scale: 1.01,
                    borderRadius: 20,
                    child: card,
                  ),
          ),
        ),
        PositionedDirectional(
          end: 0,
          top: wide ? width / _ratio : 0,
          child: IconButton(
            onPressed: onClose,
            tooltip: 'general.close'.tr(),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.close_rounded, size: 18),
            color: Colors.white.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }

  /// The picture's own shape, within what a card can carry.
  double get _ratio =>
      ready.ratio >= _wide ? ready.ratio.clamp(_wide, 4.0) : ready.ratio;

  Widget _picture() => Image(
    image: ready.picture,
    fit: BoxFit.cover,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  Widget _across(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(height: width / _ratio, child: _picture()),
      Expanded(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 44, 12),
          child: _words(context),
        ),
      ),
    ],
  );

  Widget _beside(BuildContext context) {
    final across = math.min(132.0, width * 0.36);
    final tall = (across / _ratio).clamp(56.0, 112.0);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 40, 12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: math.min(across, tall * _ratio),
              height: tall,
              child: _picture(),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(child: _words(context)),
        ],
      ),
    );
  }

  Widget _words(BuildContext context) {
    final subtitle = ready.item.subtitle?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: ShapeDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            shape: const StadiumBorder(),
          ),
          child: Text(
            'home.ad'.tr(),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          ready.item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 12.5,
              height: 1.3,
            ),
          ),
        ],
      ],
    );
  }
}
