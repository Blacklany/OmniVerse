import 'package:material_ui/material_ui.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';

class BookSourcesSheet extends StatefulWidget {
  const BookSourcesSheet({super.key, required this.state});
  final AppState state;

  @override
  State<BookSourcesSheet> createState() => _BookSourcesSheetState();
}

class _BookSourcesSheetState extends State<BookSourcesSheet> {
  final TextEditingController _inputCtrl = TextEditingController();
  bool _importing = false;

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final raw = _inputCtrl.text.trim();
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请粘贴书源订阅链接或 Legado JSON')),
      );
      return;
    }
    setState(() => _importing = true);
    try {
      final looksJson = raw.startsWith('[') || raw.startsWith('{');
      final parsed = looksJson
          ? widget.state.bookSourceService.parseLegadoJson(raw)
          : await widget.state.bookSourceService.importFromUrl(raw);
      if (parsed.isEmpty) throw Exception('未识别到有效的 Legado 书源 JSON');
      widget.state.addBookSources(parsed);
      _inputCtrl.clear();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '成功导入 ${parsed.length} 个 Legado 书源（已全部启用，可直接搜书）',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.88,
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
                    'Legado (阅读 3.0) 书源管理',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '粘贴订阅链接或 JSON 书源数组，兼容 ruleSearch / ruleToc / ruleContent / replaceRegex',
                    style: TextStyle(fontSize: 11.5, color: AppPalette.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: Column(
              children: [
                TextField(
                  controller: _inputCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: '输入书源 JSON 订阅 URL，或直接粘贴 [ { "bookSourceName": ... } ]',
                    filled: true,
                    fillColor: AppPalette.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFF59E0B),
                          foregroundColor: Colors.black,
                        ),
                        onPressed: _importing ? null : _import,
                        icon: _importing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.download_done_rounded),
                        label: const Text(
                          '导入书源',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
              children: [
                if (widget.state.bookSources.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      '还没有书源。粘贴 Legado（阅读 3.0）书源订阅链接或 JSON 数组导入，导入后即可搜书阅读。',
                      style: TextStyle(color: AppPalette.textSecondary, height: 1.55),
                    ),
                  ),
                ...widget.state.bookSources.map((src) {
                return Card(
                  color: AppPalette.elevated,
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            src.bookSourceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        QualityBadge(
                          label: src.bookSourceGroup,
                          color: const Color(0xFFF59E0B),
                        ),
                      ],
                    ),
                    subtitle: Text(
                      '${src.bookSourceUrl}\n搜索规则: ${src.ruleSearch['bookList'] ?? '本地索引'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                    isThreeLine: true,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: src.enabled,
                          activeThumbColor: const Color(0xFFF59E0B),
                          onChanged: (_) {
                            widget.state.toggleBookSource(
                              src.bookSourceName,
                              src.bookSourceUrl,
                            );
                            setState(() {});
                          },
                        ),
                        IconButton(
                          tooltip: '删除书源',
                          icon: const Icon(Icons.delete_outline_rounded, size: 20),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('删除书源「${src.bookSourceName}」？'),
                                content: const Text('删除后立即生效，重启也不会回来。已加入书架的书会保留，但其目录/正文将无法再从该书源加载。'),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
                                ],
                              ),
                            );
                            if (ok == true) {
                              widget.state.removeBookSource(
                                src.bookSourceName,
                                src.bookSourceUrl,
                              );
                              if (mounted) setState(() {});
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
