import 'package:material_ui/material_ui.dart';

/// Responsive layout helpers (iPad support).
///
/// Poster grids scale column count with width so a poster stays roughly
/// phone-sized instead of ballooning on iPad: 390pt phone -> 3 columns
/// (~117pt posters), 820pt iPad portrait -> 5 (~150pt), 1180pt iPad
/// landscape -> 8 (~135pt). Aspect ratio is preserved by the grid delegate.
int posterColumns(double width) {
  if (width >= 1100) return 8;
  if (width >= 900) return 7;
  if (width >= 700) return 5;
  if (width >= 520) return 4;
  return 3;
}

/// Card grids (IPTV channels, music quick picks, hub tools): 2 on phone,
/// 3 on iPad portrait, 4 on iPad landscape.
int cardColumns(double width) {
  if (width >= 1100) return 4;
  if (width >= 700) return 3;
  return 2;
}

/// List-oriented screens (music/novels/IPTV/hub) cap content width and
/// center it on large screens instead of stretching rows edge to edge.
Widget responsiveBody(Widget child) {
  return Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 920),
      child: child,
    ),
  );
}
