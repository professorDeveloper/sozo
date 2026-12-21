part of 'player_page.dart';

/// The one-time "Try the new player?" offer.
extension _PlayerNativeOffer on _PlayerPageState {
  /// Asked as the viewer leaves a player they really watched in, over the page
  /// they return to: it used to open on top of the film as it started.
  void _offerNativeControlsAfter() {
    if (!_nativeOffer || _playbackWatch.elapsed < const Duration(minutes: 1)) {
      return;
    }
    final hive = _hive;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final page = AppRouter.router.routerDelegate.navigatorKey.currentContext;
      if (page == null || !page.mounted) return;
      unawaited(presentNativeControlsOffer(page, hive));
    });
  }
}
