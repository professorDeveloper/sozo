import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/new_mark.dart';
import 'package:soplay/features/home/domain/entities/home_data_entity.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_state.dart';
import 'package:soplay/features/tonight/data/tonight_pool.dart';
import 'package:soplay/features/tonight/presentation/widgets/tonight_art.dart';

/// The way to the "What do we watch tonight?" page from Home and Search.
/// Draws nothing while there is nothing to suggest.
class TonightEntry extends StatefulWidget {
  const TonightEntry({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsets padding;

  @override
  State<TonightEntry> createState() => _TonightEntryState();
}

class _TonightEntryState extends State<TonightEntry> {
  final TonightPool? _pool = getIt.isRegistered<TonightPool>()
      ? getIt<TonightPool>()
      : null;

  HomeDataEntity? _home;
  List<String?>? _posters;
  bool _seen = true;
  Timer? _later;

  @override
  void initState() {
    super.initState();
    _pool?.changes.addListener(_onChanges);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Under the player, where history changes every few seconds, it waits.
    final seen = TickerMode.valuesOf(context).enabled;
    if (seen && !_seen) _onChanges();
    _seen = seen;
  }

  @override
  void dispose() {
    _later?.cancel();
    _pool?.changes.removeListener(_onChanges);
    super.dispose();
  }

  void _onChanges() {
    _later?.cancel();
    _later = Timer(const Duration(milliseconds: 300), () {
      if (mounted && _seen) setState(() => _posters = null);
    });
  }

  List<String?> _pick(TonightPool pool) {
    if (!pool.isWatching) return const [];
    final home = _home;
    return [
      for (final title
          in pool
              .picker()
              .pick([...pool.own(), if (home != null) ...pool.rails(home)])
              .take(3))
        title.movie.thumbnail,
    ];
  }

  Future<void> _open() async {
    await context.push('/tonight');
    if (mounted) _onChanges();
  }

  @override
  Widget build(BuildContext context) {
    final pool = _pool;
    if (pool == null) return const SizedBox.shrink();
    final home = context.select<HomeBloc, HomeDataEntity?>(
      (bloc) => switch (bloc.state) {
        HomeLoaded(:final homeData) => homeData,
        _ => null,
      },
    );
    if (!identical(home, _home)) {
      _home = home;
      _posters = null;
    }
    final found = _posters ??= _pick(pool);
    if (found.isEmpty) return const SizedBox.shrink();
    final posters = [
      for (final poster in found)
        if (poster != null && poster.isNotEmpty) poster,
    ];
    return Padding(
      padding: widget.padding,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: MergeSemantics(
            child: Semantics(
              button: true,
              child: HoverTap(
                onTap: _open,
                borderRadius: 20,
                scale: 1.01,
                haptic: true,
                child: Container(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 14, 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: _words(context)),
                      if (posters.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        TonightFan(posters: posters, height: 58),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _words(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Flexible(
            child: Text(
              'tonight.title'.tr(),
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                height: lineHeightFor(context, 1.25),
              ),
            ),
          ),
          const NewBadge(['tonight']),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        'tonight.entry_hint'.tr(),
        style: TextStyle(
          color: AppColors.textSecondary,
          fontSize: 13,
          height: lineHeightFor(context, 1.3),
        ),
      ),
    ],
  );
}
