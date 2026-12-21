import 'package:soplay/core/text/search_fold.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/tracker/data/tracker_link_store.dart';

/// How long My List has to be before it is worth a search field: about what a
/// phone shows without scrolling.
const int myListSearchFrom = 13;

/// The titles of [items] that [query] names, in the order they came.
///
/// [names] holds what else a title is known by, under
/// [TrackerLinkStore.keyFor]. A list keeps one title, the source's; the name
/// AniList, MyAnimeList or Trakt gives the same thing is stored with its link.
List<FavoriteEntity> searchMyList(
  List<FavoriteEntity> items,
  String query, {
  Map<String, Set<String>> names = const {},
}) {
  final q = searchFold(query);
  if (q.isEmpty) return items;
  return [
    for (final item in items)
      if ([
        item.title,
        ...?names[TrackerLinkStore.keyFor(item.provider, item.contentUrl)],
      ].any((name) => searchFoldMatches(searchFold(name), q)))
        item,
  ];
}

/// What [searchMyList] takes for `names`, from links given as
/// (provider, content url, title).
Map<String, Set<String>> namesByTitle(
  Iterable<(String provider, String contentUrl, String title)> links,
) {
  final names = <String, Set<String>>{};
  for (final (provider, contentUrl, title) in links) {
    if (title.trim().isEmpty) continue;
    names
        .putIfAbsent(TrackerLinkStore.keyFor(provider, contentUrl), () => {})
        .add(title);
  }
  return names;
}
