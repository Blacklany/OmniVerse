import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/responsive.dart';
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
  String _query = '';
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
    final byGroup = switch (_selectedGroup) {
      '全部' => all,
      '收藏' => all.where((c) => c.isFavorite).toList(),
      _ => all.where((c) => c.group == _selectedGroup).toList(),
    };
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return byGroup;
    return byGroup
        .where(
          (c) =>
              c.name.toLowerCase().contains(q) ||
              c.group.toLowerCase().contains(q),
        )
        .toList();
  }

  void _openSources() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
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


  Color _latencyColor(IptvChannel ch) => ch.latencyMs <= 0
      ? AppPalette.textSecondary
      : (ch.latencyMs < 300
            ? AppPalette.successText
            : (ch.latencyMs < 1000
                  ? AppPalette.amberText
                  : Colors.redAccent));

  String _latencyLabel(IptvChannel ch) => ch.latencyMs > 0
      ? '${ch.latencyMs}ms'
      : (ch.latencyMs < 0 ? '不可达' : '未测速');

  /// Schedule a local notification 1 minute before the next EPG
  /// programme on this channel (native UNUserNotificationCenter).
  Future<void> _remindNext(IptvChannel ch) async {
    final now = DateTime.now();
    final next = ch.nextProgram(now);
    if (next == null || !next.start.isAfter(now)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('这个频道没有可预约的下一档节目（需要 EPG 节目单）')),
      );
      return;
    }
    final fireAt = next.start.subtract(const Duration(minutes: 1));
    var ok = false;
    try {
      ok = await const MethodChannel('omniverse/reminders')
              .invokeMethod<bool>('schedule', {
            'id': 'iptv_${ch.id}_${next.start.millisecondsSinceEpoch}',
            'title': '${ch.name} 即将播出',
            'body':
                '${DateFormat('HH:mm').format(next.start)} ${next.title}',
            'epochSeconds': fireAt.millisecondsSinceEpoch / 1000,
          }) ??
          false;
    } on MissingPluginException {
      ok = false;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '已预约：${DateFormat('HH:mm').format(next.start)} ${ch.name}《${next.title}》，开播前 1 分钟提醒'
              : '预约失败：请在系统设置里允许 OmniVerse 通知后重试',
        ),
      ),
    );
  }

  Widget _remindButton(IptvChannel ch, DateTime now) {
    final next = ch.nextProgram(now);
    if (next == null || !next.start.isAfter(now)) {
      return const SizedBox.shrink();
    }
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: '预约下一档：${next.title}',
      onPressed: () => _remindNext(ch),
      icon: Icon(
        Icons.notifications_none_rounded,
        color: AppPalette.textSecondary,
        size: 20,
      ),
    );
  }

  Widget _favoriteButton(IptvChannel ch) => IconButton(
    visualDensity: VisualDensity.compact,
    onPressed: () => widget.state.toggleIptvFavorite(ch.id),
    icon: Icon(
      ch.isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
      color: ch.isFavorite ? Colors.amber : AppPalette.textSecondary,
      size: 20,
    ),
  );

  /// Vertical single-column channel row (default layout): logo, name,
  /// group / current program, latency and favorite on one line.
  Widget _channelRow(IptvChannel ch, DateTime now) {
    final cur = ch.currentProgram(now);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppPalette.iptvSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _playChannel(ch),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 52,
                height: 40,
                child: ProceduralArtwork(
                  title: ch.name,
                  paletteStart: ch.paletteStart,
                  paletteEnd: ch.paletteEnd,
                  accentHex: ch.accentHex,
                  icon: Icons.live_tv_rounded,
                  borderRadius: 8,
                  showTitle: false,
                  imageUrl: ch.logoUrl,
                ),
              ),
              const SizedBox(width: 10),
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
                    const SizedBox(height: 2),
                    Text(
                      cur != null
                          ? '${ch.group} · 正在：${cur.title}'
                          : ch.group,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.circle, size: 7, color: _latencyColor(ch)),
              const SizedBox(width: 4),
              Text(
                _latencyLabel(ch),
                style: TextStyle(fontSize: 10.5, color: _latencyColor(ch)),
              ),
              _remindButton(ch, now),
              _favoriteButton(ch),
            ],
          ),
        ),
      ),
    );
  }

  /// Two-column grid channel card (optional layout).
  Widget _channelGridCard(IptvChannel ch, DateTime now) {
    final cur = ch.currentProgram(now);
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.iptvSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.hairline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _playChannel(ch),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 44,
                    height: 34,
                    child: ProceduralArtwork(
                      title: ch.name,
                      paletteStart: ch.paletteStart,
                      paletteEnd: ch.paletteEnd,
                      accentHex: ch.accentHex,
                      icon: Icons.live_tv_rounded,
                      borderRadius: 8,
                      showTitle: false,
                      imageUrl: ch.logoUrl,
                    ),
                  ),
                  const Spacer(),
                  _favoriteButton(ch),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                ch.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                cur != null ? '正在：${cur.title}' : ch.group,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: AppPalette.textSecondary,
                ),
              ),
            ],
          ),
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
      body: responsiveBody(CustomScrollView(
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
                tooltip: widget.state.iptvGridView ? '切换竖直列表' : '切换网格',
                onPressed: () =>
                    widget.state.setIptvGridView(!widget.state.iptvGridView),
                icon: Icon(
                  widget.state.iptvGridView
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                ),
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
                        Text(
                          '点右上角添加图标，导入 M3U 订阅链接/文本或 Xtream Codes 登录，可选填 XMLTV EPG 节目单。导入后点频道即可播放。',
                          style: TextStyle(color: AppPalette.textSecondary, height: 1.55),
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
                              color: Colors.white,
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

                // Channel search
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: '搜索频道名或分组',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      isDense: true,
                      filled: true,
                      fillColor: AppPalette.iptvSurface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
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
                                  : AppPalette.hairline,
                            ),
                          ),
                          child: Text(
                            g,
                            style: TextStyle(
                              color: active ? Colors.black : AppPalette.textPrimary,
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

                // Channels: vertical list (default) or grid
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
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text('没有符合条件的频道。换个分组或清空搜索试试；收藏频道点星标后会出现在这里。',
                              style: TextStyle(color: AppPalette.textSecondary)),
                        ),
                      if (widget.state.iptvGridView)
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cardColumns(
                                    MediaQuery.sizeOf(context).width),
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 1.55,
                              ),
                          itemCount: channels.length,
                          itemBuilder: (_, i) =>
                              _channelGridCard(channels[i], now),
                        )
                      else
                        ...channels.map((ch) => _channelRow(ch, now)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      )),
    );
  }
}
