import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// "Trying another source in 5", with a way to say no.
///
/// A count rather than an instant switch: another source can be another dub or
/// another cut, so the viewer gets to stop it. It waits while something covers
/// the player or the app is in the background.
class SourceFailoverCountdown extends StatefulWidget {
  const SourceFailoverCountdown({
    super.key,
    required this.onElapsed,
    required this.onCancel,
    this.seconds = 5,
  });

  final VoidCallback onElapsed;
  final VoidCallback onCancel;
  final int seconds;

  @override
  State<SourceFailoverCountdown> createState() =>
      _SourceFailoverCountdownState();
}

class _SourceFailoverCountdownState extends State<SourceFailoverCountdown> {
  late int _left = widget.seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    if (_left > 1) {
      setState(() => _left--);
      return;
    }
    _timer?.cancel();
    widget.onElapsed();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              'player.failover_in'.tr(args: ['$_left']),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          TextButton(
            onPressed: widget.onCancel,
            child: Text('general.cancel'.tr()),
          ),
        ],
      ),
    );
  }
}
