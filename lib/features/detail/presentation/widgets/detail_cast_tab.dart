import 'package:easy_localization/easy_localization.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/detail/domain/entities/cast_entity.dart';
import 'package:soplay/features/detail/presentation/pages/actor_page.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_empty_state.dart';

class DetailCastTab extends StatelessWidget {
  const DetailCastTab({
    super.key,
    required this.cast,
    this.director,
    this.provider,
  });

  final List<CastEntity> cast;
  final String? director;

  /// The title's own source: whom the actor page asks first.
  final String? provider;

  @override
  Widget build(BuildContext context) {
    final hasDirector = director != null && director!.trim().isNotEmpty;

    if (cast.isEmpty && !hasDirector) {
      return DetailEmptyState(
        icon: Icons.people_outline_rounded,
        message: 'detail.no_cast'.tr(),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasDirector)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _DirectorTile(director: director!.trim()),
            ),
          if (hasDirector && cast.isNotEmpty) const SizedBox(height: 16),
          if (cast.isNotEmpty)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              itemCount: cast.length,
              // 0.78 left the cell exactly as tall as its contents, so any
              // two-line name or a bumped system font size overflowed it.
              gridDelegate: responsiveGridDelegate(
                context: context,
                mobileCrossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 14,
                childAspectRatio: 0.70,
              ),
              itemBuilder: (_, i) =>
                  _CastGridCard(cast: cast[i], provider: provider),
            ),
        ],
      ),
    );
  }
}

class _DirectorTile extends StatelessWidget {
  const _DirectorTile({required this.director});
  final String director;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border, width: 0.6),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.movie_creation_outlined,
            color: AppColors.textHint,
            size: 18,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              'movie.director'.tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textHint,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              director,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CastGridCard extends StatelessWidget {
  const _CastGridCard({required this.cast, this.provider});
  final CastEntity cast;
  final String? provider;

  /// The character, when the record names one apart from the person. Line one
  /// of the card, because the face above it is the character's.
  String? get _role {
    final role = cast.role?.trim();
    return role == null || role.isEmpty ? null : role;
  }

  @override
  Widget build(BuildContext context) {
    final role = _role;
    // Line one is the character where there is one, and the person otherwise;
    // line two is then the person rather than the word "Actor", which said
    // nothing and truncated the name above it in a ~110pt cell.
    final primary = role ?? cast.name.trim();
    final secondary = cast.isCharacter
        ? 'detail.character'.tr()
        : role == null
        ? 'detail.actor'.tr()
        : cast.name.trim();
    final card = _card(primary, secondary);
    if (cast.isCharacter) return card;

    return HoverTap(
      onTap: () {
        // The person, never the character-and-person string this used to
        // send: the actor page turns this straight into a search slug.
        final query = cast.lookupName;
        if (query.isEmpty) return;
        context.push(
          '/actor',
          extra: ActorArgs(
            name: query,
            // The picture is the character's face whenever a character is
            // named, so it is not this person's portrait and must not be
            // flown into the actor page's hero as one.
            image: role == null ? cast.image : '',
            role: role,
            provider: provider,
            tmdbPersonId: cast.tmdbPersonId,
          ),
        );
      },
      child: card,
    );
  }

  Widget _card(String primary, String secondary) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border, width: 0.6),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _CastAvatar(name: primary, imageUrl: cast.image),
        const SizedBox(height: 8),
        Flexible(
          child: Text(
            primary.isNotEmpty ? primary : '—',
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          secondary,
          maxLines: 1,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textHint,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class _CastAvatar extends StatelessWidget {
  const _CastAvatar({required this.name, required this.imageUrl});
  final String name;
  final String imageUrl;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length > 1 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    final t = name.trim();
    return t.isNotEmpty ? t[0].toUpperCase() : '?';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.surfaceVariant,
        border: Border.all(color: AppColors.border, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: imageUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: imageUrl,
              httpHeaders: posterImageHeaders(imageUrl),
              fit: BoxFit.cover,
              memCacheWidth: (64 * MediaQuery.devicePixelRatioOf(context))
                  .round(),
              fadeInDuration: const Duration(milliseconds: 160),
              errorWidget: (_, _, _) => _Initials(initials: _initials),
              placeholder: (_, _) => _Initials(initials: _initials),
            )
          : _Initials(initials: _initials),
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.initials});
  final String initials;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surfaceVariant,
      alignment: Alignment.center,
      child: Text(
        initials,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
