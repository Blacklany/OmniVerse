import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/app_themes.dart';

/// Search-history chips: tap to re-run, × to delete one, 清空 to clear
/// all. Rendered only when there is history.
class SearchHistoryBar extends StatelessWidget {
  const SearchHistoryBar({
    super.key,
    required this.history,
    required this.onPick,
    required this.onRemove,
    required this.onClear,
    this.accent = const Color(0xFFE50914),
  });

  final List<String> history;
  final ValueChanged<String> onPick;
  final ValueChanged<String> onRemove;
  final VoidCallback onClear;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.history_rounded, size: 15, color: AppPalette.textSecondary),
              const SizedBox(width: 5),
              Text(
                '搜索历史',
                style: TextStyle(fontSize: 12, color: AppPalette.textSecondary),
              ),
              const Spacer(),
              TextButton(
                onPressed: onClear,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(40, 24),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('清空', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in history)
                InputChip(
                  label: Text(q, style: const TextStyle(fontSize: 12.5)),
                  avatar: Icon(Icons.search_rounded, size: 14, color: accent),
                  onPressed: () => onPick(q),
                  onDeleted: () => onRemove(q),
                  deleteIcon: const Icon(Icons.close_rounded, size: 14),
                  backgroundColor: AppPalette.card,
                  side: BorderSide(
                    color: AppPalette.hairline,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// AirPlay route picker (native AVRoutePickerView via platform view).
/// Routes the audio output; video rendered by mpv/AVPlayer-texture
/// cannot be mirrored by this control, which the tooltip states.
class AirPlayRouteButton extends StatelessWidget {
  const AirPlayRouteButton({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'AirPlay 音频路由（视频画面不投屏）',
      child: SizedBox(
        width: size,
        height: size,
        child: const UiKitView(
          viewType: 'omniverse/airplay_route_picker',
          creationParamsCodec: StandardMessageCodec(),
        ),
      ),
    );
  }
}
