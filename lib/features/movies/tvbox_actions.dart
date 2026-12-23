import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/tvbox_service.dart';

/// Shared TVBox import flow used by both the unified plugin center and the
/// TVBox browsing screen, so adding a config works identically in both
/// places. Returns the imported config, or null if the user cancelled the
/// warehouse picker. Throws on fetch/parse failure.
Future<TvboxConfig?> importTvboxConfigInput({
  required BuildContext context,
  required AppState state,
  required String input,
}) async {
  final warehouses = input.startsWith('{')
      ? TvboxService.warehouseUrls(input)
      : const <({String name, String url})>[];
  if (warehouses.isNotEmpty) {
    if (!context.mounted) return null;
    final picked = await showDialog<({String name, String url})>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('选择仓库'),
        children: warehouses
            .map((w) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, w),
                  child: Text(w.name),
                ))
            .toList(),
      ),
    );
    if (picked == null) return null;
    final config =
        await state.tvboxService.fetchConfig(picked.url, name: picked.name);
    state.addTvboxConfig(config);
    return config;
  }
  if (input.startsWith('{')) {
    final config = state.tvboxService.parseConfig(input);
    state.addTvboxConfig(config);
    return config;
  }
  // URL: could be a warehouse list or a config.
  final config = await state.tvboxService.fetchConfig(input);
  state.addTvboxConfig(config);
  return config;
}

/// Imports a config's lives into the IPTV section. Returns the number of
/// channels imported; per-live failures are reported via [onError].
Future<int> importTvboxLivesToIptv({
  required AppState state,
  required TvboxConfig config,
  void Function(String message)? onError,
}) async {
  var total = 0;
  for (final live in config.lives) {
    try {
      final channels = await state.tvboxService.fetchLiveChannels(live);
      if (channels.isEmpty) continue;
      state.addIptvSource(
        IptvPlaylistSource(
          id: 'tvbox_live_${live.url.hashCode.abs()}',
          name: live.name.isEmpty ? 'TVBox 直播' : live.name,
          url: live.url,
          channelCount: channels.length,
        ),
        channels,
      );
      total += channels.length;
    } catch (e) {
      onError?.call('直播「${live.name}」导入失败：$e');
    }
  }
  return total;
}

String tvboxImportSummary(TvboxConfig config) {
  final base = '已导入：${config.sites.length} 个站点（采集站 ${config.cmsSites}，'
      'JS 站点 ${config.jsSites}，'
      'Python/JAR 不支持 ${config.sites.length - config.supportedSites}），'
      '解析 ${config.parses.length}，直播 ${config.lives.length}'
      '${config.skippedEntries > 0 ? '，跳过坏条目 ${config.skippedEntries} 个' : ''}';
  if (config.supportedSites == 0) {
    return '$base。这份配置没有可用站点，都是 Python/JAR 爬虫站，iOS 无运行时不支持；'
        '请换一份含采集站（type 0/1/4）或 drpy JS 站点的配置';
  }
  return base;
}
