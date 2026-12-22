import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../widgets/shared_widgets.dart';
import 'book_sources_sheet.dart';
import 'novel_reader_screen.dart';

class NovelsScreen extends StatefulWidget {
  const NovelsScreen({
    super.key,
    required this.state,
    required this.onOpenSearch,
  });

  final AppState state;
  final VoidCallback onOpenSearch;

  @override
  State<NovelsScreen> createState() => _NovelsScreenState();
}

class _NovelsScreenState extends State<NovelsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<BookItem> _remoteResults = [];
  bool _searching = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openBookSources() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141418),
      builder: (_) => BookSourcesSheet(state: widget.state),
    );
  }

  void _openReader(BookItem book, {bool startListening = false}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NovelReaderScreen(
          state: widget.state,
          book: book,
          autoStartTts: startListening,
        ),
      ),
    );
  }

  String? _searchError;

  Future<void> _searchAcrossSources() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    final enabled = widget.state.bookSources.where((s) => s.enabled).toList();
    if (enabled.isEmpty) {
      setState(() => _searchError = '还没有启用的书源。点右上角书源图标，导入 Legado 书源后再搜书。');
      return;
    }
    setState(() { _searching = true; _searchError = null; });
    final found = <BookItem>[];
    final errors = <String>[];
    await Future.wait(enabled.map((src) async {
      try {
        found.addAll(await widget.state.bookSourceService.searchBooks(src, q));
      } catch (e) {
        errors.add('${src.bookSourceName}：$e');
      }
    }));
    if (!mounted) return;
    setState(() {
      _searching = false;
      _remoteResults = found;
      _searchError = found.isEmpty
          ? (errors.isEmpty
              ? '已检索 ${enabled.length} 个书源，没有搜到「$q」。换个书名或导入更多书源试试。'
              : '没有搜到结果。${errors.take(2).join('；')}')
          : null;
    });
  }

  Future<void> _addAndOpen(BookItem book) async {
    final source = widget.state.sourceForBook(book);
    var toOpen = book;
    if (source != null && book.chapters.isEmpty) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
      try {
        toOpen = await widget.state.bookSourceService.fetchBookDetail(source, book);
      } catch (e) {
        if (mounted) Navigator.pop(context);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('目录加载失败：$e'), duration: const Duration(seconds: 5)),
          );
        }
        return;
      }
      if (mounted) Navigator.pop(context);
    }
    widget.state.addBookToShelf(toOpen);
    if (mounted) _openReader(toOpen);
  }

  @override
  Widget build(BuildContext context) {
    final enabledSources =
        widget.state.bookSources.where((s) => s.enabled).length;

    return Scaffold(
      backgroundColor: const Color(0xFF0E0D11),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: const Color(0xFF0E0D11).withValues(alpha: 0.94),
            title: Row(
              children: [
                const Text(
                  '星幕书城',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                QualityBadge(
                  label: '$enabledSources 书源 · 听书',
                  color: const Color(0xFFF59E0B),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Legado 自定义书源管理',
                onPressed: _openBookSources,
                icon: const Icon(Icons.source_rounded),
              ),
              IconButton(
                tooltip: '全局搜索',
                onPressed: widget.onOpenSearch,
                icon: const Icon(Icons.search_rounded),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Search Bar across Legado book sources
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onSubmitted: (_) => _searchAcrossSources(),
                          decoration: InputDecoration(
                            hintText: '聚合搜索已启用的 Legado 书源…',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFF1A1920),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFF59E0B),
                          foregroundColor: Colors.black,
                        ),
                        onPressed: _searching ? null : _searchAcrossSources,
                        child: _searching
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('搜书'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Quick Book Source Banner
                  InkWell(
                    onTap: _openBookSources,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF2B2111), Color(0xFF17161C)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.menu_book_rounded,
                              color: Color(0xFFF59E0B),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '兼容阅读 3.0 (Legado) JSON 书源',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '支持 URL 订阅、JSON 粘贴、CSS 规则与净化正则；听书用 iOS 系统语音。含 JS 规则的书源可能无法解析。',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.white.withValues(alpha: 0.68),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
                    ),
                  ),

                  if (_searchError != null) ...[
                    const SizedBox(height: 14),
                    Text(_searchError!,
                        style: const TextStyle(color: Colors.orangeAccent, height: 1.5, fontSize: 12.5)),
                  ],
                  if (_remoteResults.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      '书源搜索结果 (${_remoteResults.length})',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._remoteResults.map(
                      (b) => Card(
                        color: const Color(0xFF1A1920),
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(b.title),
                          subtitle: Text('${b.author} · ${b.sourceName}'),
                          trailing: FilledButton.tonal(
                            onPressed: () => _addAndOpen(b),
                            child: const Text('加书架'),
                          ),
                          onTap: () => _addAndOpen(b),
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 22),
                  const Text(
                    '我的书架',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  if (widget.state.books.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        '书架还是空的。先导入书源，再在上方搜书，点「加书架」即可阅读和听书。',
                        style: TextStyle(color: Colors.white60, height: 1.55),
                      ),
                    ),
                  ...widget.state.books.map(
                    (book) => Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF18171F),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () => _openReader(book),
                            child: SizedBox(
                              width: 82,
                              height: 112,
                              child: ProceduralArtwork(
                                title: book.title,
                                subtitle: book.author,
                                paletteStart: book.paletteStart,
                                paletteEnd: book.paletteEnd,
                                accentHex: 0xFFF59E0B,
                                icon: Icons.auto_stories_rounded,
                                borderRadius: 10,
                                imageUrl: book.coverUrl,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        book.title,
                                        style: const TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    QualityBadge(
                                      label: book.status,
                                      color: const Color(0xFFF59E0B),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${book.author} · ${book.category} · ${book.wordCountLabel}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.white.withValues(alpha: 0.6),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  book.intro,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.white.withValues(alpha: 0.78),
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                          side: BorderSide(
                                            color: Colors.white.withValues(
                                              alpha: 0.28,
                                            ),
                                          ),
                                        ),
                                        onPressed: () => _openReader(book),
                                        icon: const Icon(
                                          Icons.chrome_reader_mode_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          '阅读',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: const Color(0xFFF59E0B),
                                          foregroundColor: Colors.black,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                        ),
                                        onPressed: () => _openReader(
                                          book,
                                          startListening: true,
                                        ),
                                        icon: const Icon(
                                          Icons.headphones_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          '听书',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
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
