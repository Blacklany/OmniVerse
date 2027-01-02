import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import '../core/theme/app_themes.dart';
import 'cached_artwork_image.dart';
import 'shared_widgets.dart';

/// Cinema-wall visual language (v1.3.0), modelled on the reference
/// screenshots the user supplied: big horizontal category cards with
/// blurred poster backdrops, a mixed poster wall (first row large,
/// then a denser grid) with title/rating overlaid on the artwork's
/// bottom gradient, and a hidden left source drawer. Ordinary
/// frosted glass only -- no liquid-glass simulation.
const Color cinemaAccent = Color(0xFFFF9F2E);

/// One entry of the top category rail.
class CinemaCategory {
  const CinemaCategory({
    required this.label,
    required this.selected,
    required this.onTap,
    this.imageUrl,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Real poster from this category, blurred behind the label.
  /// Null falls back to a dark gradient (never a fake poster).
  final String? imageUrl;
}

/// Top horizontal rail of large category cards: blurred poster
/// backdrop, centred white label, orange indicator bar under the
/// selected card.
class CinemaCategoryRail extends StatelessWidget {
  const CinemaCategoryRail({super.key, required this.items});

  final List<CinemaCategory> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return SizedBox(
      height: wide ? 104 : 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final item = items[i];
          return PressScale(
            child: GestureDetector(
              onTap: item.onTap,
              child: Container(
                width: wide ? 190 : 152,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF2A2A33), Color(0xFF121216)],
                  ),
                  border: Border.all(
                    color: item.selected
                        ? cinemaAccent.withValues(alpha: 0.65)
                        : Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.imageUrl != null &&
                        item.imageUrl!.startsWith('http'))
                      CachedArtworkImage(
                        url: item.imageUrl,
                        fit: BoxFit.cover,
                        cacheWidth: 320,
                        fallback: const SizedBox.shrink(),
                      ),
                    // Blur whatever poster is behind, then darken so
                    // the white label reads in both themes.
                    BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                      child: ColoredBox(
                        color: Colors.black.withValues(
                          alpha: item.selected ? 0.34 : 0.48,
                        ),
                      ),
                    ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(
                              alpha: item.selected ? 1 : 0.88,
                            ),
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            shadows: const [
                              Shadow(color: Colors.black54, blurRadius: 8),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (item.selected)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 10,
                        child: Center(
                          child: Container(
                            width: 28,
                            height: 4,
                            decoration: BoxDecoration(
                              color: cinemaAccent,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Section title (large, left) with a small count on the right,
/// e.g. 推荐 ...... 20 部.
class CinemaSectionHeader extends StatelessWidget {
  const CinemaSectionHeader({
    super.key,
    required this.title,
    this.countLabel,
    this.onViewAll,
  });

  final String title;
  final String? countLabel;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.3,
                color: AppPalette.textPrimary,
              ),
            ),
          ),
          if (countLabel != null && countLabel!.isNotEmpty)
            Text(
              countLabel!,
              style: TextStyle(
                fontSize: 12.5,
                color: AppPalette.textSecondary,
              ),
            ),
          if (onViewAll != null)
            InkWell(
              onTap: onViewAll,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '查看全部',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: AppPalette.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Poster card with title (and rating/subtitle when the source
/// really provides them) overlaid on the artwork's bottom
/// gradient -- no text row under the poster. The gradient always
/// lands near-black so white text reads in light mode too.
class OverlayPosterCard extends StatelessWidget {
  const OverlayPosterCard({
    super.key,
    required this.title,
    this.subtitle = '',
    this.imageUrl,
    this.badgeLabel,
    this.heroTag,
    this.large = false,
    this.onTap,
    this.onLongPress,
  });

  final String title;

  /// Rating / remarks / year line, only when real. Empty = hidden.
  final String subtitle;
  final String? imageUrl;
  final String? badgeLabel;
  final String? heroTag;
  final bool large;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  static const double radius = 16;

  @override
  Widget build(BuildContext context) {
    final hasImage = imageUrl != null && imageUrl!.startsWith('http');
    final artwork = Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2A2A33), Color(0xFF121216)],
            ),
          ),
        ),
        if (hasImage)
          CachedArtworkImage(
            url: imageUrl,
            fit: BoxFit.cover,
            cacheWidth: large ? 560 : 380,
            fallback: const SizedBox.shrink(),
          )
        else
          Center(
            child: Text(
              title.trim().isEmpty ? '影' : title.trim().characters.first,
              style: TextStyle(
                fontSize: large ? 44 : 30,
                fontWeight: FontWeight.w900,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
          ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Color(0x33000000),
                  Color(0xD9000000),
                ],
                stops: [0.45, 0.72, 1.0],
              ),
            ),
          ),
        ),
        if (badgeLabel != null && badgeLabel!.isNotEmpty)
          Positioned(
            top: 8,
            right: 8,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 110),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                badgeLabel!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 10,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: large ? 17 : 14.5,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  shadows: const [
                    Shadow(color: Colors.black54, blurRadius: 8),
                  ],
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.82),
                    fontSize: large ? 13 : 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    return PressScale(
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: heroTag == null
              ? artwork
              : Hero(tag: heroTag!, child: artwork),
        ),
      ),
    );
  }
}

/// Mixed poster wall as slivers: first row large cards (2 on
/// phone, 3 on iPad), the rest in a denser grid (3 on phone,
/// scaling up on iPad). [builder] receives the index and whether
/// the card is in the large first row. An optional [footer]
/// (load-more button etc.) renders under the wall.
List<Widget> cinemaWallSlivers({
  required BuildContext context,
  required int itemCount,
  required Widget Function(int index, bool large) builder,
  Widget? footer,
  double bottomInset = 16,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final bigCols = width >= 760 ? 3 : 2;
  final smallCols = width >= 1100
      ? 6
      : width >= 760
          ? 5
          : 3;
  final bigCount = itemCount < bigCols ? itemCount : bigCols;
  return [
    if (bigCount > 0)
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < bigCols; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: i < bigCount
                      ? AspectRatio(
                          aspectRatio: 0.70,
                          child: builder(i, true),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      ),
    if (itemCount > bigCount) ...[
      const SliverToBoxAdapter(child: SizedBox(height: 12)),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverGrid.builder(
          itemCount: itemCount - bigCount,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: smallCols,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.66,
          ),
          itemBuilder: (_, i) => builder(bigCount + i, false),
        ),
      ),
    ],
    if (footer != null)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: footer,
        ),
      ),
    SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
  ];
}

/// One row of the source drawer.
class CinemaDrawerEntry {
  const CinemaDrawerEntry({
    required this.label,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.icon = Icons.folder_outlined,
  });

  final String label;
  final String? subtitle;
  final bool selected;
  final IconData icon;
  final VoidCallback onTap;
}

/// Dark rounded left drawer panel (来源): sectioned folder-icon
/// list, current entry orange-outlined with a check. Always dark,
/// like the reference, in both themes.
class CinemaSourceDrawer extends StatelessWidget {
  const CinemaSourceDrawer({
    super.key,
    required this.sections,
    this.footer,
  });

  /// Section title -> entries. Empty sections are skipped.
  final List<(String, List<CinemaDrawerEntry>)> sections;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Drawer(
      width: width >= 760 ? 360 : width * 0.78,
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 10, 0, 10),
          decoration: BoxDecoration(
            color: const Color(0xF2141418),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(22, 22, 22, 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder_copy_outlined,
                      color: Colors.white,
                      size: 26,
                    ),
                    SizedBox(width: 12),
                    Text(
                      '来源',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                  children: [
                    for (final (title, entries) in sections)
                      if (entries.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
                          child: Text(
                            title,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.55),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        for (final e in entries) _row(e),
                      ],
                  ],
                ),
              ),
              if (footer != null) footer!,
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(CinemaDrawerEntry e) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: e.selected
            ? cinemaAccent.withValues(alpha: 0.16)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: e.onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: e.selected ? cinemaAccent : Colors.transparent,
                width: 1.4,
              ),
            ),
            child: Row(
              children: [
                if (e.selected)
                  Container(
                    width: 22,
                    height: 22,
                    decoration: const BoxDecoration(
                      color: cinemaAccent,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Colors.black,
                    ),
                  )
                else
                  Icon(
                    e.icon,
                    size: 22,
                    color: Colors.white.withValues(alpha: 0.75),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        e.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (e.subtitle != null && e.subtitle!.isNotEmpty)
                        Text(
                          e.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                            fontSize: 11.5,
                          ),
                        ),
                    ],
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

/// Floating circular frosted button (source drawer / plugin centre)
/// overlaid on the poster wall, like the reference's bottom-left
/// round buttons. Sits above the existing bottom navigation --
/// it does not replace it.
class CinemaRoundButton extends StatelessWidget {
  const CinemaRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PressScale(
        child: GestureDetector(
          onTap: onTap,
          child: ClipOval(
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                ),
                child: Icon(icon, color: Colors.white, size: 24),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
