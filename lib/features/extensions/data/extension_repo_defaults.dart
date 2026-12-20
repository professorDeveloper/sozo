import 'package:soplay/features/extensions/domain/entities/extension_repo_entity.dart';

/// Compiled-in fallback for the "Recommended" lists.
///
/// Used when the backend is unreachable or has no entries for a kind, so the
/// sources pages are never empty on a fresh install with no connectivity. The
/// backend list wins whenever it has anything for that kind — that is the point
/// of moving these server-side.
///
/// The urls here are the *current* ones as of this build. The manga entry
/// points at `index.pb`, which is what Keiyoushi publishes; its `index.min.json`
/// is a two-entry "Outdated App" stub, so the `.json` url resolves to zero
/// installable sources.
///
/// `yuzono/manga-repo` used to be listed here alongside it and is gone.
/// Verified 2026-08-31: its `index.pb` now 404s, its `index.min.json` is the
/// same "Outdated App" / "Update to Mihon 0.20.1+" stub, and its README is
/// Keiyoushi's — the project folded into Keiyoushi, which this list already
/// carries. Recommending it did not fail loudly; it installed the two stub
/// entries, which is why the report was that the wrong thing appeared rather
/// than that nothing did.
///
/// The anime repo is a different story and stays: `yuzono/anime-repo` is alive
/// (253 extensions, apks served from `repo/apk/`, both checked the same day).
class ExtensionRepoDefaults {
  const ExtensionRepoDefaults._();

  static const List<ExtensionRepoEntity> all = [
    // --- Zangetsu ---------------------------------------------------------
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.zangetsu,
      name: 'Zangetsu Sources',
      description: 'Anime, movies and live TV · 90 sources',
      url:
          'https://raw.githubusercontent.com/Spyhell/zangetsu-experiment-repo/main/index.json',
      badge: '90',
      order: 0,
    ),

    // --- CloudStream ------------------------------------------------------
    // CloudStream's own, and the only entry marked `verified` in the project's
    // repo database (recloudstream/cs-repos). Small — five providers — but
    // every one of them links against what this app ships, which is not true
    // of the large third-party repos: of 132 plugins sampled across six
    // authors, 83 reference a `com.lagradost` symbol we do not have. First,
    // because a source that works is worth more than a long list.
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.cloudstream,
      name: 'CloudStream Official',
      description: 'Maintained by CloudStream · YouTube, Twitch, Dailymotion',
      url:
          'https://raw.githubusercontent.com/recloudstream/extensions/master/repo.json',
      order: 0,
    ),
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.cloudstream,
      name: 'Phisher Extensions',
      description: 'Large collection · movies, series & anime',
      url:
          'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/refs/heads/builds/repo.json',
      order: 1,
    ),
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.cloudstream,
      name: 'AllForU',
      description: 'Movies, series & anime · many languages, Russian too',
      url:
          'https://raw.githubusercontent.com/RVRBEAST76/allforu-repo/builds/repo.json',
      order: 2,
    ),
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.cloudstream,
      name: 'CNCVerse',
      description: 'Indian cinema & TV · HDrezka in Russian',
      url:
          'https://raw.githubusercontent.com/NivinCNC/CNCVerse-Cloud-Stream-Extension/refs/heads/builds/CNC.json',
      order: 3,
    ),
    // Most of these play through ashdi.vip, which refuses viewers outside
    // Ukraine (checked from Uzbekistan 2026-12-20).
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.cloudstream,
      name: 'CakesTwix',
      description: 'Ukrainian · many sources need a Ukrainian connection',
      url:
          'https://raw.githubusercontent.com/CakesTwix/cloudstream-extensions-uk/master/repo.json',
      order: 4,
    ),

    // --- Aniyomi (anime) --------------------------------------------------
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.aniyomi,
      name: 'Yuzono Anime',
      description: 'Largest collection · 270+ sources',
      url:
          'https://raw.githubusercontent.com/yuzono/anime-repo/repo/index.min.json',
      badge: '270+',
      order: 0,
    ),
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.aniyomi,
      name: 'Secozzi',
      description: 'Jellyfin · Stremio · Torbox',
      url:
          'https://raw.githubusercontent.com/Secozzi/aniyomi-extensions/repo/index.min.json',
      order: 1,
    ),

    // --- Manga ------------------------------------------------------------
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.manga,
      name: 'Keiyoushi',
      description: 'Manga / manhwa / webtoon · 1300+ extensions',
      url:
          'https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb',
      badge: '1300+',
      order: 0,
    ),

    // --- Mangayomi (JavaScript extensions — work on iOS too) --------------
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'Kodjodevf (official)',
      // No novel index: its novel sources reuse m2k3a's ids with older code
      // from an unmaintained fork, so installing both had one replace the
      // other's.
      description: 'Manga · official Mangayomi repo',
      url:
          'https://raw.githubusercontent.com/kodjodevf/mangayomi-extensions/main/index.json',
      order: 0,
    ),
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'm2k3a',
      description: 'Manga · anime · novels',
      url:
          'https://raw.githubusercontent.com/m2k3a/mangayomi-extensions/main/index.json',
      animeUrl:
          'https://raw.githubusercontent.com/m2k3a/mangayomi-extensions/main/anime_index.json',
      novelUrl:
          'https://raw.githubusercontent.com/m2k3a/mangayomi-extensions/main/novel_index.json',
      order: 1,
    ),
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'Swakshan',
      description: 'Anime-focused community sources',
      url:
          'https://raw.githubusercontent.com/Swakshan/mangayomi-swak-extensions/main/index.json',
      animeUrl:
          'https://raw.githubusercontent.com/Swakshan/mangayomi-swak-extensions/main/anime_index.json',
      order: 2,
    ),
    // Small, but every entry counts twice here: the repo is 100% JavaScript
    // (13 anime, 4 manga, all `sourceCodeLanguage: 1`), so nothing in it is
    // skipped on the platforms that cannot run Dart sources. The bigger repos
    // are mostly the other way round — Kodjodevf is 249 Dart to 114 JS and has
    // no anime index at all, and m2k3a's anime index is 40 Dart to 24 JS.
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'Mallyd11',
      description: 'Anime & novels · all-JavaScript, runs on iOS',
      url:
          'https://raw.githubusercontent.com/Mallyd11/mangayomi-anime-extensions/main/index.json',
      animeUrl:
          'https://raw.githubusercontent.com/Mallyd11/mangayomi-anime-extensions/main/anime_index.json',
      // NovelFire, bookReadFree, Novelbuddy and J-Garden, written for the
      // app's call time limit — checked live 2026-09-24.
      novelUrl:
          'https://raw.githubusercontent.com/Mallyd11/mangayomi-anime-extensions/main/novel_index.json',
      order: 3,
    ),
    // The light-novel answer.
    //
    // Sozo could read novels and had almost nowhere to read them from: a novel
    // source here is a Mangayomi source whose index declares `itemType: novel`,
    // and those are a handful next to the manga ones. Most installs had none,
    // which is the whole reason CatalogueResolver widens the light-novel shelf
    // to the comic readers and has to caveat every answer it gets back. This
    // index is 279 novel sources.
    //
    // A different ecosystem, reached through the same runtime: an LNReader
    // plugin is a CommonJS bundle rather than a Mangayomi class, and the shim
    // in `assets/js/lnreader.js` turns it into the same object shape. Nothing
    // downstream — search, home, detail, chapters, the reader, downloads, EPUB
    // export — can tell the two apart.
    //
    // 284 plugins. 140 read end to end (list, search, detail, chapter)
    // through the adapter from a plain client, 24 of them only with the fixed
    // builds the app carries (LnReaderPatches); about 30 more sit behind a
    // Cloudflare challenge the app solves. Checked 2026-09-24.
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'LNReader',
      description: 'Light novels · 200+ live sources',
      badge: '200+',
      url:
          'https://raw.githubusercontent.com/LNReader/lnreader-plugins/plugins/v3.0.0/.dist/plugins.min.json',
      novelUrl:
          'https://raw.githubusercontent.com/LNReader/lnreader-plugins/plugins/v3.0.0/.dist/plugins.min.json',
      order: 4,
    ),
    // Arabic light novels: kolnovel, mknov, markazriwayat, cenele.
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'Arabic novels (9vsv6)',
      description: 'Arabic light novels · kolnovel, mknov and more',
      url:
          'https://raw.githubusercontent.com/9vsv6/mangayomi-ar-extensions/main/novel_index.json',
      novelUrl:
          'https://raw.githubusercontent.com/9vsv6/mangayomi-ar-extensions/main/novel_index.json',
      order: 5,
    ),
    // LNReader plugins outside the official index. Every source named below
    // read end to end (search, detail, chapter text) on 2026-09-24.
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'SpaceBattles & SV',
      description: 'Fan fiction & quests · SpaceBattles, SufficientVelocity',
      url:
          'https://raw.githubusercontent.com/greatnameincoming/lnreader-custom-plugins/plugins/v1.0.0/.dist/plugins.min.json',
      novelUrl:
          'https://raw.githubusercontent.com/greatnameincoming/lnreader-custom-plugins/plugins/v1.0.0/.dist/plugins.min.json',
      order: 6,
    ),
    // Four of its seven read: KariStudio, MZNovels, DarkStar (brightnovels)
    // and LeafStudio. Its MyNovels shares the official plugin's id, so one
    // replaces the other; both sit behind Cloudflare.
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'Tausif-Husine',
      description: 'Translated web novels · KariStudio, MZNovels and more',
      url:
          'https://raw.githubusercontent.com/Tausif-Husine/LNreader-Plugins/plugins/v3.0.0/.dist/plugins.min.json',
      novelUrl:
          'https://raw.githubusercontent.com/Tausif-Husine/LNreader-Plugins/plugins/v3.0.0/.dist/plugins.min.json',
      order: 7,
    ),
    // Bilinovel reads end to end; Wenku8 sits behind Cloudflare, which the
    // app solves and a plain client cannot. Checked 2026-09-24.
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'Chinese novels (shiragou)',
      description: 'Chinese light novels · Bilinovel, Wenku8',
      url:
          'https://raw.githubusercontent.com/shiragou/mangayomi-extensions/main/novel_index.json',
      novelUrl:
          'https://raw.githubusercontent.com/shiragou/mangayomi-extensions/main/novel_index.json',
      order: 8,
    ),
    // Both read end to end on 2026-09-24.
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'Dakrataz',
      description: 'Translated web novels · NoBadNovel, Boti Translation',
      url:
          'https://raw.githubusercontent.com/Dakrataz/my-lnreader-plugins/main/plugins.min.json',
      novelUrl:
          'https://raw.githubusercontent.com/Dakrataz/my-lnreader-plugins/main/plugins.min.json',
      order: 9,
    ),
    ExtensionRepoEntity(
      kind: ExtensionRepoKind.mangayomi,
      name: 'The Wandering Inn',
      description: 'Web serial · the whole of The Wandering Inn',
      url:
          'https://raw.githubusercontent.com/lovepreet-bugbounty/wanderinginn-plugin/main/plugins.min.json',
      novelUrl:
          'https://raw.githubusercontent.com/lovepreet-bugbounty/wanderinginn-plugin/main/plugins.min.json',
      order: 10,
    ),
  ];

  static List<ExtensionRepoEntity> forKind(ExtensionRepoKind kind) =>
      all.where((r) => r.kind == kind).toList()
        ..sort((a, b) => a.order.compareTo(b.order));
}
