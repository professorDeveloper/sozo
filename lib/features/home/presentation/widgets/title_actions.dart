import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/content/rating_text.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/edition/title_address.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/share_sheet.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/widgets/action_sheet.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/domain/main_action.dart';
import 'package:soplay/features/detail/domain/services/catalogue_detail.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/presentation/widgets/main_action_text.dart';
import 'package:soplay/features/history/data/chapter_read.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';
import 'package:soplay/features/home/presentation/widgets/home_ui_helpers.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/my_list/presentation/widgets/add_to_folder_sheet.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

enum _TitleAction {
  play,
  addToList,
  removeFromList,
  folder,
  status,
  details,
  share,
}

/// A card's title as the lists on this device know it.
class TitleListing {
  TitleListing._({
    required this.source,
    required this.link,
    required this.urls,
    required this.entity,
  });

  factory TitleListing.of(MovieEntity movie, {String? provider}) {
    final asked =
        provider ?? (movie.provider.isNotEmpty ? movie.provider : null);
    final current = getIt<HiveService>().getCurrentProvider();
    final source =
        asked ?? Catalogue.forUrl(movie.url, current: current)?.id ?? current;
    // A catalogue title is watched and saved under the source found for it.
    final link = Catalogue.isId(source)
        ? getIt<CatalogueResolver>().remembered(source, movie.url)
        : null;
    return TitleListing._(
      source: source,
      link: link,
      urls: {movie.url, ?link?.contentUrl},
      entity: FavoriteEntity(
        provider: link?.providerId ?? source,
        contentUrl: link?.contentUrl ?? movie.url,
        title: movieTitle(movie),
        thumbnail: movie.thumbnail ?? '',
      ),
    );
  }

  /// Tells when [isSaved] or [isPrivate] may have changed.
  static Listenable get changes => Listenable.merge([
    getIt<MyListLocalDataSource>().revision,
    getIt<PrivateListService>().revision,
  ]);

  final String source;
  final CatalogueLink? link;
  final Set<String> urls;
  final FavoriteEntity entity;

  List<String> get _saved =>
      urls.where(getIt<MyListLocalDataSource>().isFavoriteByUrl).toList();
  bool get isSaved => _saved.isNotEmpty;
  bool get isPrivate => urls.any(getIt<PrivateListService>().contains);

  Future<void> add(ScaffoldMessengerState messenger) async {
    if (await getIt<AddFavoriteUseCase>()(entity) is Success) {
      _say(messenger, 'detail.added_to_my_list'.tr());
    }
  }

  Future<void> remove(ScaffoldMessengerState messenger) async {
    for (final url in _saved) {
      await getIt<RemoveFavoriteUseCase>()(url);
    }
    _say(messenger, 'detail.removed_from_my_list'.tr());
  }
}

/// What a long press on a poster opens, drawn from what the card already
/// holds and what is stored on the device: opening it asks no source anything.
///
/// [provider] is the source the card opens with. [onDetails] is the card's own
/// tap, for cards whose tap does more than open the page.
Future<void> showTitleActions(
  BuildContext context, {
  required MovieEntity movie,
  String? provider,
  VoidCallback? onDetails,
}) async {
  if (movie.url.isEmpty) return;
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final share = ShareSheet.of(context);

  final asked = provider ?? (movie.provider.isNotEmpty ? movie.provider : null);
  final listing = TitleListing.of(movie, provider: provider);
  final TitleListing(:source, :link, :urls, :entity) = listing;

  final history = getIt<HistoryService>();
  final started = urls.map(history.get).nonNulls.firstOrNull;
  final play = mainActionOf(
    started,
    reader: (started?.provider ?? source).opensReader,
    read: started != null && chapterRead(started),
  );
  final private = listing.isPrivate;
  final lists = getIt<UserListsRepository>();
  final status = UserListKind.shown
      .where((kind) => urls.any((url) => lists.contains(kind, url)))
      .firstOrNull;

  final folders = [
    if (!private)
      for (final folder in getIt<ListFolderStore>().folders())
        if (folder.holds(urls)) folder.name,
  ];

  final action = await showActionSheet<_TitleAction>(
    context,
    title: movieTitle(movie),
    header: _TitleHeader(movie: movie),
    actions: [
      if (!kStoreEdition ||
          !Catalogue.isId(source) ||
          link != null ||
          started != null)
        SheetAction(
          value: _TitleAction.play,
          icon: play.icon,
          iconColor: AppColors.primary,
          label: play.label,
        ),
      if (!private)
        !listing.isSaved
            ? SheetAction(
                value: _TitleAction.addToList,
                icon: Icons.add_rounded,
                label: 'detail.add_to_my_list_action'.tr(),
              )
            : SheetAction(
                value: _TitleAction.removeFromList,
                icon: Icons.check_rounded,
                label: 'detail.remove_from_my_list_action'.tr(),
              ),
      if (!private)
        SheetAction(
          value: _TitleAction.folder,
          icon: folders.isEmpty
              ? Icons.create_new_folder_outlined
              : Icons.folder_rounded,
          iconColor: folders.isEmpty ? null : AppColors.primary,
          label: 'my_list.folder_add'.tr(),
          hint: folders.isEmpty ? null : folders.join(', '),
        ),
      if (!private)
        SheetAction(
          value: _TitleAction.status,
          icon: status?.icon ?? Icons.label_outline_rounded,
          iconColor: status == null ? null : AppColors.primary,
          label: status?.labelKey.tr() ?? 'my_list.set_status'.tr(),
        ),
      SheetAction(
        value: _TitleAction.details,
        icon: Icons.info_outline_rounded,
        label: 'player.fault.details'.tr(),
      ),
      SheetAction(
        value: _TitleAction.share,
        icon: Icons.ios_share_rounded,
        label: 'general.share'.tr(),
      ),
    ],
  );

  switch (action) {
    case _TitleAction.play:
      router.push(
        '/detail',
        extra: DetailArgs(
          contentUrl: started?.contentUrl ?? movie.url,
          provider: started?.provider ?? asked,
          preview: movie,
          autoPlay: true,
          resumeEpisodeIndex: started?.episodeIndex,
        ),
      );
    case _TitleAction.addToList:
      await listing.add(messenger);
    case _TitleAction.removeFromList:
      await listing.remove(messenger);
    case _TitleAction.folder:
      if (context.mounted) {
        await showAddToFolder(context, title: entity, urls: urls);
      }
    case _TitleAction.status:
      if (context.mounted) await _pickStatus(context, entity, urls, status);
    case _TitleAction.details:
      if (onDetails != null) {
        onDetails();
      } else {
        router.push(
          '/detail',
          extra: DetailArgs(
            contentUrl: movie.url,
            provider: asked,
            preview: movie,
          ),
        );
      }
    case _TitleAction.share:
      final url = titleShareLink(contentUrl: movie.url, provider: source);
      await share.text([movieTitle(movie), ?url].join('\n'));
    case null:
      break;
  }
}

/// The status in force is ticked, and picking it again clears it.
Future<void> _pickStatus(
  BuildContext context,
  FavoriteEntity entity,
  Set<String> urls,
  UserListKind? current,
) async {
  final picked = await showActionSheet<UserListKind>(
    context,
    title: entity.title,
    actions: [
      for (final kind in UserListKind.shown)
        SheetAction(
          value: kind,
          icon: kind == current ? Icons.check_circle_rounded : kind.icon,
          iconColor: kind == current ? AppColors.primary : null,
          label: kind.labelKey.tr(),
        ),
    ],
  );
  if (picked == null) return;
  final lists = getIt<UserListsRepository>();
  if (picked != current) {
    await lists.add(picked, entity);
    return;
  }
  for (final url in urls.where((url) => lists.contains(picked, url))) {
    await lists.remove(picked, url);
  }
}

/// The same sheet for a saved title, which knows less about itself.
Future<void> showFavoriteActions(
  BuildContext context,
  FavoriteEntity item, {
  VoidCallback? onDetails,
}) => showTitleActions(
  context,
  movie: MovieEntity(
    externalId: '',
    title: item.title,
    description: item.description,
    slug: '',
    url: item.contentUrl,
    provider: item.provider,
    thumbnail: item.thumbnail,
    year: null,
    rating: null,
    qualities: null,
    category: '',
  ),
  provider: item.provider,
  onDetails: onDetails,
);

void _say(ScaffoldMessengerState messenger, String text) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

class _TitleHeader extends StatelessWidget {
  const _TitleHeader({required this.movie});

  final MovieEntity movie;

  @override
  Widget build(BuildContext context) {
    final rating = ratingText(movie.rating);
    final description = plainDescription(movie.description);
    const metaStyle = TextStyle(
      color: AppColors.textSecondary,
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            height: 94,
            child: HomeNetworkImage(
              url: movie.thumbnail,
              borderRadius: BorderRadius.circular(8),
              placeholderIcon: Icons.movie_outlined,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  movieTitle(movie),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (movie.year != null || rating != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        if (movie.year != null)
                          Text('${movie.year}', style: metaStyle),
                        if (movie.year != null && rating != null)
                          const SizedBox(width: 10),
                        if (rating != null) ...[
                          const Icon(
                            Icons.star_rounded,
                            color: AppColors.rating,
                            size: 15,
                          ),
                          const SizedBox(width: 3),
                          Text(rating, style: metaStyle),
                        ],
                      ],
                    ),
                  ),
                if (description.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
