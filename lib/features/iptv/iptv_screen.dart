import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';
import '../movies/video_player_screen.dart';
import 'iptv_sources_sheet.dart';

class IptvScreen extends StatefulWidget {
  const IptvScreen({
    super.key,
    required this.state,
    required this.onOpenSearch,
  });

  final AppState state;
  final VoidCallback onOpenSearch;

  @override
  State<IptvScreen> createState() => _IptvScreenState();
}

class _IptvScreenState extends State<IptvScreen> {
  String _selectedGroup = '全部';
  bool _testingLatency = false;

  List<String> get _groups {
    final unique = <String>{'全部', '收藏'};
    for (final c in widget.state.iptvChannels) {
      unique.add(c.group);
    }
    return unique.toList();
  }

  List<IptvChannel> get _filteredChannels {
    final all = widget.state.iptvChannels;
    if (_selectedGroup == '全部') return all;
    if (_selectedGroup == '收藏') return all.where((c) => c.isFavorite).toList();
    return all.where((c) => c.group == _selectedGroup).toList();
  }

  void _openSources() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xE60F141F),
      builder: (_) => IptvSourcesSheet(state: widget.state),
    );
  }

  Future<void> _testLatencies() async {
    final targets = _filteredChannels.take(20).toList();
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('还没有频道，先添加 M3U/Xtream 订阅')),
      );
      return;
    }
    setState(() => _testingLatency = true);
    for (final ch in targets) {
      final ms = await widget.state.iptvService.pingChannel(ch);
      widget.state.updateChannelLatency(ch.id, ms);
    }
    if (mounted) {
      setState(() => _testingLatency = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已检测当前列表前 ${targets.length} 个频道（不可达显示为不可达）')),
      );
    }
  }

  void _playChannel(IptvChannel ch) {
    widget.state.recordHistory(
      HistoryItem(
        id: ch.id,
        section: AppSection.iptv,
        title: ch.name,
        subtitle: 'IPTV · ${ch.group}${ch.resolution.isEmpty ? '' : ' · ${ch.resolution}'}',
        progress: 1.0,
        paletteStart: ch.paletteStart,
        paletteEnd: ch.paletteEnd,
        updatedAt: DateTime.now(),
      ),
    );
    final streamList = widget.state.iptvChannels
        .map(
          (c) => StremioStream(
            id: c.id,
            name: c.name,
            title: c.group,
            url: c.streamUrl,
            quality: c.resolution.isEmpty ? '直播' : c.resolution,
            addonName: 'IPTV 直播',
          ),
        )
        .toList();
    final current = streamList.firstWhere(
      (s) => s.id == ch.id,
      orElse: () => streamList.first,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          state: widget.state,
          title: 'LIVE · ${ch.name}',
          stream: current,
          availableStreams: streamList,
          accentHex: ch.accentHex,
          httpHeaders: {
            if (ch.userAgent != null && ch.userAgent!.isNotEmpty)
              'User-Agent': ch.userAgent!,
            if (ch.referrer != null && ch.referrer!.isNotEmpty)
              'Referer': ch.referrer!,
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final channels = _filteredChannels;
    final featured = channels.isNotEmpty
        ? channels.first
        : (widget.state.iptvChannels.isNotEmpty
              ? widget.state.iptvChannels.first
              : null);
    final curProg = featured?.currentProgram(now);
    final fmt = DateFormat('HH:mm');

    return Scaffold(
      backgroundColor: AppPalette.iptvBg,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: AppPalette.iptvBg,
            title: Row(
              children: [
                const Text(
                  'IPTV 电视墙',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                QualityBadge(
                  label: '${widget.state.iptvChannels.length} 频道',
                  color: AppPalette.iptvAccent,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: '测速检活',
                onPressed: _testingLatency ? null : _testLatencies,
                icon: _testingLatency
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.speed_rounded),
              ),
              IconButton(
                tooltip: '管理 M3U / Xtream / EPG',
                onPressed: _openSources,
                icon: const Icon(Icons.add_to_queue_rounded),
              ),
              IconButton(
                tooltip: '全局搜索',
                onPressed: widget.onOpenSearch,
                icon: const Icon(Icons.search_rounded),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.state.iptvChannels.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('还没有频道', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        const Text(
                          '点右上角添加图标，导入 M3U 订阅链接/文本或 Xtream Codes 登录，可选填 XMLTV EPG 节目单。导入后点频道即可播放。',
                          style: TextStyle(color: Colors.white60, height: 1.55),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _openSources,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('添加 IPTV 订阅'),
                        ),
                      ],
                    ),
                  )
                else if (featured != null)
                // Featured Live Broadcast Card
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: GestureDetector(
                    onTap: () => _playChannel(featured),
                    child: Container(
                      height: 186,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(featured.paletteStart),
                            Color(featured.paletteEnd),
                          ],
                        ),
                        border: Border.all(
                          color: AppPalette.iptvAccent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const QualityBadge(
                                label: 'IPTV 直播源',
                                color: AppPalette.iptvLive,
                                filled: true,
                              ),
                              const SizedBox(width: 8),
                              if (featured.resolution.isNotEmpty)
                                QualityBadge(
                                  label: featured.resolution,
                                  color: AppPalette.iptvAccent,
                                ),
                              const Spacer(),
                              Text(
                                featured.latencyMs > 0
                                    ? '${featured.latencyMs}ms'
                                    : (featured.latencyMs < 0 ? '不可达' : '未测速'),
                                style: TextStyle(
                                  color: featured.latencyMs > 0
                                      ? Colors.greenAccent
                                      : Colors.white54,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Text(
                            featured.name,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (curProg != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              '正在播出：${curProg.title} (${fmt.format(curProg.start)} - ${fmt.format(curProg.end)})',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.8),
                              ),
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: curProg.progressAt(now),
                                minHeight: 4,
                                backgroundColor: Colors.white24,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  AppPalette.iptvAccent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                // Group Tabs
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: _groups.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final g = _groups[i];
                      final active = g == _selectedGroup;
                      return GestureDetector(
                        onTap: () => setState(() => _selectedGroup = g),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: active
                                ? AppPalette.iptvAccent
                                : AppPalette.iptvSurface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: active
                                  ? AppPalette.iptvAccent
                                  : Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Text(
                            g,
                            style: TextStyle(
                              color: active ? Colors.black : Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),

                // Channel Grid / EPG Cards
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    shellBottomContentInset(context, widget.state),
                  ),
                  child: Column(
                    children: [
                      if (channels.isEmpty && widget.state.iptvChannels.isNotEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Text('这个分组下没有频道。收藏频道点星标后会出现在这里。',
                              style: TextStyle(color: Colors.white60)),
                        ),
                      ...channels.map((ch) {
                      final cur = ch.currentProgram(now);
                      final next = ch.nextProgram(now);
                      final latencyColor = ch.latencyMs <= 0
                          ? Colors.white38
                          : (ch.latencyMs < 300
                                ? Colors.greenAccent
                                : (ch.latencyMs < 1000
                                      ? Colors.amber
                                      : Colors.redAccent));
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: AppPalette.iptvSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _playChannel(ch),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 68,
                                  height: 54,
                                  child: ProceduralArtwork(
                                    title: ch.name,
                                    paletteStart: ch.paletteStart,
                                    paletteEnd: ch.paletteEnd,
                                    accentHex: ch.accentHex,
                                    icon: Icons.live_tv_rounded,
                                    borderRadius: 10,
                                    showTitle: false,
                                    imageUrl: ch.logoUrl,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              ch.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          if (ch.resolution.isNotEmpty)
                                            QualityBadge(
                                              label: ch.resolution,
                                              color: AppPalette.iptvAccent,
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        cur != null
                                            ? '正在：${cur.title}'
                                            : ch.group,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Colors.white.withValues(
                                            alpha: 0.78,
                                          ),
                                        ),
                                      ),
                                      if (next != null)
                                        Text(
                                          '稍后：${fmt.format(next.start)} ${next.title}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: Colors.white.withValues(
                                              alpha: 0.48,
                                            ),
                                          ),
                                        ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.circle,
                                            size: 7,
                                            color: latencyColor,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            ch.latencyMs > 0
                                                ? '${ch.latencyMs}ms'
                                                : (ch.latencyMs < 0 ? '不可达' : '未测速'),
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: latencyColor,
                                            ),
                                          ),
                                          if (cur != null) ...[
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                                child: LinearProgressIndicator(
                                                  value: cur.progressAt(now),
                                                  minHeight: 3,
                                                  backgroundColor: Colors.white12,
                                                  valueColor:
                                                      const AlwaysStoppedAnimation<
                                                        Color
                                                      >(AppPalette.iptvAccent),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: () =>
                                      widget.state.toggleIptvFavorite(ch.id),
                                  icon: Icon(
                                    ch.isFavorite
                                        ? Icons.star_rounded
                                        : Icons.star_border_rounded,
                                    color: ch.isFavorite
                                        ? Colors.amber
                                        : Colors.white38,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                      }),
                    ],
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
