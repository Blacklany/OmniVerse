import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';

class PlaylistImportSheet extends StatefulWidget {
  const PlaylistImportSheet({super.key, required this.state});
  final AppState state;

  @override
  State<PlaylistImportSheet> createState() => _PlaylistImportSheetState();
}

class _PlaylistImportSheetState extends State<PlaylistImportSheet> {
  final TextEditingController _inputCtrl = TextEditingController();
  bool _parsing = false;
  PlaylistImportPlatform? _detectedPlatform;
  String _playlistName = '';
  List<ImportedTrackCandidate> _candidates = [];

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _parseAndMatch() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先粘贴歌单链接或歌单文本')),
      );
      return;
    }
    setState(() => _parsing = true);
    try {
      final (platform, name, rawItems) =
          await widget.state.playlistImportService.parseInput(text);
      final matched = await widget.state.playlistImportService.matchOnline(
        rawItems,
        kuwoEnabled: widget.state.kuwoEnabled,
        neteaseEnabled: widget.state.neteaseEnabled,
      );
      if (!mounted) return;
      setState(() {
        _parsing = false;
        _detectedPlatform = platform;
        _playlistName = name;
        _candidates = matched;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _parsing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), duration: const Duration(seconds: 6)),
      );
    }
  }

  void _confirmImport() {
    if (_candidates.isEmpty) return;
    final selected = _candidates.where((c) => c.selected).toList();
    final importedTracks = selected.asMap().entries.map((entry) {
      final c = entry.value;
      if (c.matchedTrack != null) return c.matchedTrack!;
      return MusicTrack(
        id: 'imp_${DateTime.now().millisecondsSinceEpoch}_${entry.key}',
        title: c.rawTitle,
        artist: c.rawArtist,
        album: c.album.isEmpty ? _playlistName : c.album,
        durationSeconds: 0,
        paletteStart: _detectedPlatform?.colorHex ?? 0xFF334155,
        paletteEnd: 0xFF0F172A,
        sourcePluginName: '导入歌单',
        codec: 'MP3',
        bitrateLabel: '播放时匹配酷我/网易云',
      );
    }).toList();

    final platform = _detectedPlatform ?? PlaylistImportPlatform.fileText;
    widget.state.addPlaylist(
      MusicPlaylist(
        id: 'pl_imp_${DateTime.now().millisecondsSinceEpoch}',
        title: _playlistName,
        subtitle:
            '来自 ${platform.label} · ${importedTracks.length} 首',
        creator: '跨平台导入',
        paletteStart: platform.colorHex,
        paletteEnd: 0xFF0F172A,
        tracks: importedTracks,
        originPlatform: platform,
        importedAt: DateTime.now(),
      ),
    );
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已导入「$_playlistName」，共 ${importedTracks.length} 首歌曲'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppPalette.forMusicStyle(widget.state.musicUiStyle);
    final platforms = PlaylistImportPlatform.values
        .where((p) => p != PlaylistImportPlatform.fileText)
        .toList();

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.9,
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppPalette.dragHandle,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '跨平台歌单导入',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '网易云公开歌单链接可直接导入；其他平台请粘贴歌单文本/M3U/CSV/JSON，导入后自动匹配酷我/网易云播放',
                    style: TextStyle(fontSize: 11.5, color: AppPalette.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
              children: [
                // All 10 supported platforms chip wall
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: platforms.map((p) {
                    final active = _detectedPlatform == p;
                    return ActionChip(
                      label: Text(
                        p.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: active ? Colors.black : AppPalette.textPrimary,
                        ),
                      ),
                      backgroundColor: active
                          ? Color(p.colorHex)
                          : Color(p.colorHex).withValues(alpha: 0.16),
                      side: BorderSide(
                        color: Color(p.colorHex).withValues(alpha: 0.55),
                      ),
                      onPressed: () => setState(() => _detectedPlatform = p),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _inputCtrl,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText:
                        '粘贴网易云公开歌单链接，或每行「歌名 - 歌手」的歌单文本 / M3U / CSV / JSON…',
                    filled: true,
                    fillColor: AppPalette.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.accent,
                          foregroundColor: tokens.onAccent,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _parsing ? null : _parseAndMatch,
                        icon: _parsing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.auto_fix_high_rounded),
                        label: const Text(
                          '解析并匹配酷我/网易云',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_candidates.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      if (_detectedPlatform != null) ...[
                        QualityBadge(
                          label: _detectedPlatform!.label,
                          color: Color(_detectedPlatform!.colorHex),
                          filled: true,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          '$_playlistName（${_candidates.length} 首）',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ..._candidates.asMap().entries.map((entry) {
                    final i = entry.key;
                    final c = entry.value;
                    return CheckboxListTile(
                      value: c.selected,
                      activeColor: tokens.accent,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        c.rawTitle,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        c.matchedTrack != null
                            ? '${c.rawArtist}  →  已匹配${c.matchedTrack!.sourcePluginName}'
                            : '${c.rawArtist}  ·  未匹配到，播放时会再试酷我/网易云',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: c.matchedTrack != null
                              ? AppPalette.successText
                              : AppPalette.textSecondary,
                        ),
                      ),
                      onChanged: (v) {
                        setState(() {
                          _candidates[i] = c.copyWith(selected: v ?? true);
                        });
                      },
                    );
                  }),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.textPrimary,
                      foregroundColor: AppPalette.cinemaBg,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _confirmImport,
                    icon: const Icon(Icons.playlist_add_check_rounded),
                    label: Text(
                      '确认导入已选 ${_candidates.where((c) => c.selected).length} 首到曲库',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
