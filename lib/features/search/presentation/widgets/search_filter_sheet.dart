import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/app_chip.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';

class SearchFilterSelection {
  const SearchFilterSelection({this.genre = ''});

  final String genre;

  bool get hasActiveFilter => genre.isNotEmpty;

  SearchFilterSelection copyWith({String? genre}) {
    return SearchFilterSelection(genre: genre ?? this.genre);
  }
}

class SearchFilterSheet extends StatefulWidget {
  const SearchFilterSheet({
    super.key,
    required this.initialSelection,
    required this.genres,
    required this.onApply,
  });

  final SearchFilterSelection initialSelection;
  final List<GenreEntity> genres;
  final ValueChanged<SearchFilterSelection> onApply;

  @override
  State<SearchFilterSheet> createState() => _SearchFilterSheetState();
}

class _SearchFilterSheetState extends State<SearchFilterSheet> {
  late final SearchFilterSelection _selection = widget.initialSelection;
  String _query = '';

  /// The chips to draw, narrowed by the filter field.
  ///
  /// The selected genre is pinned first and is never filtered out. Without
  /// that, typing enough to narrow the list removes the chip showing what is
  /// currently on — so the sheet stops saying what it is doing at exactly the
  /// moment somebody is changing it, and the only way to see the current value
  /// again is to clear what they just typed.
  List<SearchFilterOption> get _options {
    final q = _query.trim().toLowerCase();
    bool hit(GenreEntity g) =>
        q.isEmpty ||
        g.name.toLowerCase().contains(q) ||
        genreText(g.name).toLowerCase().contains(q) ||
        g.slug.toLowerCase().contains(q);

    SearchFilterOption of(GenreEntity g) => SearchFilterOption(
      label: genreText(g.name.isNotEmpty ? g.name : g.slug),
      value: g.slug,
    );

    final selected = _selection.genre;
    return [
      for (final g in widget.genres)
        if (g.slug == selected) of(g),
      for (final g in widget.genres)
        if (g.slug != selected && hit(g)) of(g),
    ];
  }

  void _apply(String genre) {
    widget.onApply(_selection.copyWith(genre: genre));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 0),
      // A Column, not a scroll view: only the chips scroll, so what is chosen
      // can be taken back from any place in a long list.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SheetHandle(),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'search.filter'.tr(),
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_selection.hasActiveFilter)
                  TextButton(
                    onPressed: () => _apply(''),
                    child: Text('search.clear_filter'.tr()),
                  ),
              ],
            ),
          ),
          if (widget.genres.isNotEmpty) ...[
            // Past this many, reading the list is slower than typing.
            if (widget.genres.length > 15) ...[
              const SizedBox(height: 8),
              TextField(
                onChanged: (v) => setState(() => _query = v),
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  hintText: 'search.filter_genres_hint'.tr(),
                  hintStyle: const TextStyle(
                    color: AppColors.textHint,
                    fontSize: 16,
                  ),
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  fillColor: Colors.white.withValues(alpha: 0.08),
                  border: _field,
                  enabledBorder: _field,
                  focusedBorder: _field,
                ),
              ),
            ],
            const SizedBox(height: 16),
            // Flexible, not Expanded: a source with six genres still gets a
            // short sheet rather than one stretched to the cap.
            Flexible(
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in _options)
                      AppChip(
                        label: option.label,
                        selected: option.value == _selection.genre,
                        // The chip is the choice: there is nothing to confirm.
                        onTap: () => _apply(
                          option.value == _selection.genre ? '' : option.value,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          SizedBox(height: MediaQuery.paddingOf(context).bottom + 20),
        ],
      ),
    );
  }
}

const _field = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(26)),
  borderSide: BorderSide.none,
);

class SearchFilterOption {
  const SearchFilterOption({required this.label, required this.value});

  final String label;
  final String value;
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
