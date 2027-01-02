import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/theme/app_themes.dart';

/// A resolved episode ready to play, returned by an
/// [EpisodeSwitcher.resolve] callback. Resolution stays with the
/// ecosystem screen (TVBox/WeBox/CatPaw/Stremio) so switching
/// episodes reuses the exact same parse / pan-transfer-confirm /
/// quality-pick path as tapping the episode in the detail sheet.
class EpisodePlayTarget {
  const EpisodePlayTarget({
    required this.title,
    required this.stream,
    this.availableStreams = const [],
    this.httpHeaders = const {},
  });

  final String title;
  final StremioStream stream;
  final List<StremioStream> availableStreams;
  final Map<String, String> httpHeaders;
}

/// In-player episode list （选集）: labels for the panel, the current
/// index, and a resolver that turns an index into a playable target
/// (null = resolution failed / user cancelled a confirmation; the
/// resolver already surfaced the reason).
class EpisodeSwitcher {
  const EpisodeSwitcher({
    required this.labels,
    required this.currentIndex,
    required this.resolve,
  });

  final List<String> labels;
  final int currentIndex;
  final Future<EpisodePlayTarget?> Function(int index) resolve;

  bool get hasEpisodes => labels.length > 1;

  EpisodeSwitcher copyWithIndex(int index) => EpisodeSwitcher(
    labels: labels,
    currentIndex: index,
    resolve: resolve,
  );
}

/// Bottom panel listing every episode; current one highlighted.
/// Returns the tapped index, or null when dismissed / current tapped.
Future<int?> showEpisodePanel(
  BuildContext context, {
  required EpisodeSwitcher switcher,
  required int currentIndex,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppPalette.sheetBg,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.62,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Text(
                '选集 · 共 ${switcher.labels.length} 集',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < switcher.labels.length; i++)
                      ChoiceChip(
                        label: Text(switcher.labels[i]),
                        selected: i == currentIndex,
                        selectedColor: AppPalette.netflixRed,
                        labelStyle: TextStyle(
                          color: i == currentIndex
                              ? Colors.white
                              : AppPalette.textPrimary,
                          fontWeight: i == currentIndex
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ),
                        onSelected: (_) =>
                            Navigator.pop(ctx, i == currentIndex ? null : i),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
