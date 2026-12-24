import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';

class NovelReaderScreen extends StatefulWidget {
  const NovelReaderScreen({
    super.key,
    required this.state,
    required this.book,
    this.autoStartTts = false,
  });

  final AppState state;
  final BookItem book;
  final bool autoStartTts;

  @override
  State<NovelReaderScreen> createState() => _NovelReaderScreenState();
}

class _NovelReaderScreenState extends State<NovelReaderScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  late BookItem _bookState;
  BookItem get _book => _bookState;
  late int _chapterIdx;
  bool _loading = false;
  String? _error;
  bool _showHud = true;
  bool _showTtsDeck = false;
  Timer? _autoScrollTimer;
  int _chapterTurnDirection = 1;

  @override
  void initState() {
    super.initState();
    _bookState = widget.book;
    _chapterIdx = _book.chapters.isEmpty
        ? 0
        : _book.currentChapterIndex.clamp(0, _book.chapters.length - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _ensureLoaded();
      if (widget.autoStartTts && mounted && _book.chapters.isNotEmpty) {
        setState(() => _showTtsDeck = true);
        await widget.state.startAudiobook(_book, chapterIndex: _chapterIdx);
      }
    });
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _ensureLoaded() async {
    if (_book.chapters.isEmpty) {
      final source = widget.state.sourceForBook(_book);
      if (source == null) {
        if (mounted) {
          setState(() => _error = '这本书的书源已被删除或未导入，无法加载目录。请重新导入书源后搜索添加。');
        }
        return;
      }
      setState(() { _loading = true; _error = null; });
      try {
        final detailed = await widget.state.bookSourceService
            .fetchBookDetail(source, _book);
        if (!mounted) return;
        setState(() {
          _bookState = detailed.copyWith(
            currentChapterIndex: _book.currentChapterIndex,
          );
          _chapterIdx = _book.currentChapterIndex
              .clamp(0, _book.chapters.length - 1);
        });
        widget.state.updateBookInShelf(_book);
      } catch (e) {
        if (mounted) setState(() => _error = '目录加载失败：${_humanError(e)}');
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
    await _ensureChapterContent();
  }

  Future<void> _ensureChapterContent() async {
    if (_book.chapters.isEmpty || _chapterIdx >= _book.chapters.length) return;
    final chapter = _book.chapters[_chapterIdx];
    if (chapter.content.trim().isNotEmpty) return;
    final source = widget.state.sourceForBook(_book);
    if (source == null || (chapter.url?.isEmpty ?? true)) {
      if (mounted) {
        setState(() => _error = '本章没有正文链接，或书源已被删除。请换一个书源重新添加这本书。');
      }
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final content = await widget.state.bookSourceService
          .fetchChapterContent(source, chapter);
      if (!mounted) return;
      final chapters = List<BookChapter>.of(_book.chapters);
      chapters[_chapterIdx] = chapter.copyWith(content: content);
      setState(() => _bookState = _book.copyWith(chapters: chapters));
      widget.state.updateBookInShelf(_book);
    } catch (e) {
      if (mounted) {
        setState(() => _error = '正文加载失败：${_humanError(e)}');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _humanError(Object e) {
    final s = '$e'.replaceFirst('Exception: ', '');
    if (s.contains('FormatException') || s.contains('Scheme not')) {
      return '章节链接无法解析（书源规则问题），请换源重试';
    }
    return s;
  }

  /// Search the same title across other enabled sources and reopen
  /// this book from the chosen one, keeping the chapter position.
  Future<void> _switchSource() async {
    final sources = widget.state.bookSources
        .where((s) => s.enabled && s.bookSourceName != _book.sourceName)
        .toList();
    if (sources.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('没有其他启用的书源，先导入书源再换源')),
      );
      return;
    }
    setState(() { _loading = true; _error = null; });
    final found = <BookItem>[];
    var next = 0;
    Future<void> worker() async {
      while (next < sources.length) {
        final src = sources[next++];
        try {
          final results = await widget.state.bookSourceService
              .searchBooks(src, _book.title);
          found.addAll(results.where((b) => b.title.trim() == _book.title.trim()));
        } catch (_) {}
      }
    }

    await Future.wait([
      for (var i = 0; i < 8 && i < sources.length; i++) worker(),
    ]);
    if (!mounted) return;
    setState(() => _loading = false);
    if (found.isEmpty) {
      setState(() => _error = '其他书源没搜到《${_book.title}》，可回书架删除后重新搜索添加。');
      return;
    }
    final picked = await showDialog<BookItem>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('换源打开'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: found.length,
            itemBuilder: (_, i) => ListTile(
              title: Text(found[i].title),
              subtitle: Text('${found[i].author} · ${found[i].sourceName}'),
              onTap: () => Navigator.pop(ctx, found[i]),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final source = widget.state.sourceForBook(picked);
    if (source == null) return;
    setState(() { _loading = true; _error = null; });
    try {
      final detailed = await widget.state.bookSourceService
          .fetchBookDetail(source, picked);
      if (!mounted) return;
      widget.state.removeBookFromShelf(_book.id);
      widget.state.addBookToShelf(
        detailed.copyWith(currentChapterIndex: _chapterIdx),
      );
      setState(() {
        _bookState = detailed.copyWith(currentChapterIndex: _chapterIdx);
        _chapterIdx = _chapterIdx.clamp(0, _book.chapters.length - 1);
      });
      await _ensureChapterContent();
    } catch (e) {
      if (mounted) {
        setState(() => _error = '换源目录加载失败：${_humanError(e)}');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toggleAutoScroll() {
    widget.state.toggleReaderAutoScroll();
    _autoScrollTimer?.cancel();
    if (widget.state.readerAutoScroll) {
      _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
        if (!_scrollCtrl.hasClients) return;
        final next = _scrollCtrl.offset + 0.8;
        if (next < _scrollCtrl.position.maxScrollExtent) {
          _scrollCtrl.jumpTo(next);
        }
      });
    }
    setState(() {});
  }

  void _goChapter(int index) {
    if (index < 0 || index >= _book.chapters.length) return;
    _chapterTurnDirection = index >= _chapterIdx ? 1 : -1;
    setState(() { _chapterIdx = index; _error = null; });
    widget.state.updateBookProgress(_book.id, index);
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    _ensureChapterContent().then((_) {
      if (widget.state.isAudiobookPlaying && mounted) {
        widget.state.startAudiobook(_book, chapterIndex: index);
      }
    });
  }

  /// Speech-rate picker (v1.1.2): slider 0.5x-1.9x in 0.1 steps plus
  /// quick chips, replacing tap-to-cycle. 1.9x is the iOS AVSpeech
  /// ceiling (rate 1.0); the choice persists via AppState.
  void _showTtsRateSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final m = widget.state.ttsRateMultiplier;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        '听书语速',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${m.toStringAsFixed(1)}x',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFF59E0B),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: m.clamp(0.5, 1.9),
                    min: 0.5,
                    max: 1.9,
                    divisions: 14,
                    label: '${m.toStringAsFixed(1)}x',
                    activeColor: const Color(0xFFF59E0B),
                    onChanged: (v) {
                      widget.state.setTtsRateMultiplier(v);
                      setSheetState(() {});
                      setState(() {});
                    },
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final chip in [0.8, 1.0, 1.25, 1.5, 1.9])
                        ChoiceChip(
                          label: Text('${chip}x'),
                          selected: (m - chip).abs() < 0.051,
                          onSelected: (_) {
                            widget.state.setTtsRateMultiplier(chip);
                            setSheetState(() {});
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '新语速从下一段开始生效；最高 1.9x 是 iOS 系统语音的上限。',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showTocDrawer() {
    var descending = widget.state.tocDescending;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final total = _book.chapters.length;
          // Display row -> real chapter index. Sorting only flips the
          // list; _chapterIdx and prev/next always use chapter order.
          int chapterIndexOf(int row) =>
              descending ? total - 1 - row : row;
          final currentRow = descending
              ? total - 1 - _chapterIdx
              : _chapterIdx;
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.65,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_book.title} · 目录 ($total 章)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('toc-order-toggle'),
                          onPressed: () {
                            descending = !descending;
                            widget.state.setTocDescending(descending);
                            setSheetState(() {});
                          },
                          icon: Icon(
                            descending
                                ? Icons.arrow_upward_rounded
                                : Icons.arrow_downward_rounded,
                            size: 18,
                          ),
                          label: Text(descending ? '倒序' : '正序'),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      controller: ScrollController(
                        // Only jump to the current chapter on long TOCs;
                        // short lists start at the top.
                        initialScrollOffset: total <= 20
                            ? 0
                            : (currentRow * 56.0).clamp(
                                0.0,
                                (total * 56.0),
                              ),
                      ),
                      itemCount: total,
                      itemBuilder: (_, row) {
                        final i = chapterIndexOf(row);
                        final ch = _book.chapters[i];
                        final cur = i == _chapterIdx;
                        return ListTile(
                          title: Text(
                            ch.title,
                            style: TextStyle(
                              color: cur
                                  ? AppPalette.amberText
                                  : AppPalette.textPrimary,
                              fontWeight:
                                  cur ? FontWeight.w800 : FontWeight.w500,
                            ),
                          ),
                          trailing: cur
                              ? Icon(
                                  Icons.bookmark_rounded,
                                  color: AppPalette.amberText,
                                )
                              : null,
                          onTap: () {
                            Navigator.pop(ctx);
                            _goChapter(i);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showAppearanceSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '阅读排版与护眼主题',
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ReaderThemeMode.values.map((m) {
                    final selected = widget.state.readerTheme == m;
                    return ChoiceChip(
                      label: Text(m.label),
                      selected: selected,
                      onSelected: (_) {
                        widget.state.setReaderTheme(m);
                        setState(() {});
                        setSheetState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Text('字号'),
                    Expanded(
                      child: Slider(
                        min: 14,
                        max: 26,
                        value: widget.state.readerFontSize,
                        onChanged: (v) {
                          widget.state.setReaderFontSize(v);
                          setState(() {});
                          setSheetState(() {});
                        },
                      ),
                    ),
                    Text('${widget.state.readerFontSize.round()}'),
                  ],
                ),
                Row(
                  children: [
                    const Text('行距'),
                    Expanded(
                      child: Slider(
                        min: 1.35,
                        max: 2.25,
                        value: widget.state.readerLineHeight,
                        onChanged: (v) {
                          widget.state.setReaderLineHeight(v);
                          setState(() {});
                          setSheetState(() {});
                        },
                      ),
                    ),
                    Text(widget.state.readerLineHeight.toStringAsFixed(2)),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('自动平滑滚屏阅读'),
                  value: widget.state.readerAutoScroll,
                  onChanged: (_) {
                    _toggleAutoScroll();
                    setSheetState(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final theme = widget.state.readerTheme;
        final bg = Color(theme.backgroundHex);
        final fg = Color(theme.textHex);
        final surface = Color(theme.surfaceHex);
        if (_book.chapters.isEmpty) {
          return Scaffold(
            backgroundColor: bg,
            appBar: AppBar(backgroundColor: surface, foregroundColor: fg, title: Text(_book.title)),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: _loading
                    ? const CircularProgressIndicator()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error ?? '还没有目录，点重试从书源加载。',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: fg, height: 1.5)),
                          const SizedBox(height: 16),
                          FilledButton(onPressed: _ensureLoaded, child: const Text('重试加载目录')),
                        ],
                      ),
              ),
            ),
          );
        }
        final chapter = _book.chapters[_chapterIdx.clamp(0, _book.chapters.length - 1)];
        final paragraphs = chapter.content
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        final isListeningThis =
            widget.state.activeListeningBook?.id == _book.id;

        return Scaffold(
          backgroundColor: bg,
          body: Stack(
            children: [
              GestureDetector(
                onTap: () => setState(() => _showHud = !_showHud),
                // Swipe left/right to turn chapters (翻页).
                onHorizontalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v < -260) {
                    _goChapter(_chapterIdx + 1);
                  } else if (v > 260) {
                    _goChapter(_chapterIdx - 1);
                  }
                },
                child: SafeArea(
                  // Chapter-turn animation: fade + slide in the
                  // direction of travel, keyed by chapter.
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('chapter-$_chapterIdx'),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    builder: (context, t, child) => Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset(
                          36 * _chapterTurnDirection * (1 - t),
                          0,
                        ),
                        child: child,
                      ),
                    ),
                    child: ListView(
                    controller: _scrollCtrl,
                    padding: EdgeInsets.fromLTRB(
                      22,
                      _showHud ? 68 : 28,
                      22,
                      _showTtsDeck ? 210 : 110,
                    ),
                    children: [
                      Text(
                        chapter.title,
                        style: TextStyle(
                          color: fg,
                          fontSize: widget.state.readerFontSize + 5,
                          fontWeight: FontWeight.w800,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 32),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (paragraphs.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Column(
                            children: [
                              Text(_error ?? '本章正文尚未加载。',
                                  style: TextStyle(color: fg.withValues(alpha: 0.75), height: 1.5)),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  FilledButton(onPressed: _ensureChapterContent, child: const Text('加载正文')),
                                  const SizedBox(width: 12),
                                  OutlinedButton(onPressed: _switchSource, child: const Text('换源')),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ...paragraphs.asMap().entries.map((entry) {
                        final pIdx = entry.key;
                        final highlighted = isListeningThis &&
                            widget.state.isAudiobookPlaying &&
                            widget.state.activeListeningChapterIndex == _chapterIdx &&
                            widget.state.activeListeningParagraphIndex == pIdx;
                        return GestureDetector(
                          onLongPress: () {
                            setState(() => _showTtsDeck = true);
                            widget.state.startAudiobook(
                              _book,
                              chapterIndex: _chapterIdx,
                              paragraphIndex: pIdx,
                            );
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            margin: const EdgeInsets.only(bottom: 16),
                            padding: highlighted
                                ? const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  )
                                : EdgeInsets.zero,
                            decoration: BoxDecoration(
                              color: highlighted
                                  ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '　　${entry.value}',
                              style: TextStyle(
                                color: fg,
                                fontSize: widget.state.readerFontSize,
                                height: widget.state.readerLineHeight,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        );
                      }),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _chapterIdx > 0
                                  ? () => _goChapter(_chapterIdx - 1)
                                  : null,
                              child: const Text('上一章'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFF59E0B),
                                foregroundColor: Colors.black,
                              ),
                              onPressed: _chapterIdx < _book.chapters.length - 1
                                  ? () => _goChapter(_chapterIdx + 1)
                                  : null,
                              child: const Text('下一章'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    ),
                  ),
                ),
              ),

              // Top Reader Bar
              if (_showHud)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 36, 8, 8),
                    color: surface.withValues(alpha: 0.94),
                    child: Row(
                      children: [
                        IconButton(
                          color: fg,
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back_ios_new_rounded),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _book.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: fg,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                '长按任意段落可直接从该句开始听书',
                                style: TextStyle(
                                  color: fg.withValues(alpha: 0.6),
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '目录',
                          color: fg,
                          onPressed: _showTocDrawer,
                          icon: const Icon(Icons.format_list_bulleted_rounded),
                        ),
                        IconButton(
                          tooltip: '排版与主题',
                          color: fg,
                          onPressed: _showAppearanceSheet,
                          icon: const Icon(Icons.text_fields_rounded),
                        ),
                        IconButton(
                          tooltip: '听书面板',
                          color: _showTtsDeck ? const Color(0xFFF59E0B) : fg,
                          onPressed: () => setState(() => _showTtsDeck = !_showTtsDeck),
                          icon: const Icon(Icons.headphones_rounded),
                        ),
                      ],
                    ),
                  ),
                ),

              // Built-in TTS Audiobook Deck
              if (_showTtsDeck)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 18,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xF016161D),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.graphic_eq_rounded,
                              color: Color(0xFFF59E0B),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                widget.state.isAudiobookPlaying
                                    ? '正在朗读：第 ${widget.state.activeListeningParagraphIndex + 1} 段 · ${widget.state.ttsConfig.voiceName}'
                                    : '系统语音朗读（iOS AVSpeech）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                widget.state.stopAudiobook();
                                setState(() => _showTtsDeck = false);
                              },
                              icon: const Icon(
                                Icons.close_rounded,
                                color: Colors.white70,
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            TextButton(
                              onPressed: () => _showTtsRateSheet(context),
                              child: Text(
                                '语速 ${widget.state.ttsRateMultiplier.toStringAsFixed(1)}x',
                                style: const TextStyle(
                                  color: Color(0xFFF59E0B),
                                ),
                              ),
                            ),
                            IconButton(
                              color: Colors.white,
                              onPressed: () => _goChapter(_chapterIdx - 1),
                              icon: const Icon(Icons.skip_previous_rounded),
                            ),
                            IconButton.filled(
                              style: IconButton.styleFrom(
                                backgroundColor: const Color(0xFFF59E0B),
                                foregroundColor: Colors.black,
                              ),
                              onPressed: () {
                                if (!isListeningThis) {
                                  widget.state.startAudiobook(
                                    _book,
                                    chapterIndex: _chapterIdx,
                                  );
                                } else {
                                  widget.state.toggleAudiobookPlayPause();
                                }
                              },
                              icon: Icon(
                                widget.state.isAudiobookPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                            ),
                            IconButton(
                              color: Colors.white,
                              onPressed: () => _goChapter(_chapterIdx + 1),
                              icon: const Icon(Icons.skip_next_rounded),
                            ),
                            TextButton(
                              onPressed: () =>
                                  showSleepTimerSheet(context, widget.state),
                              child: const Text(
                                '定时',
                                style: TextStyle(color: Colors.white70),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
