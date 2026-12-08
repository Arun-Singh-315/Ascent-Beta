import '../../core/services/haptics.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/library/library_providers.dart';
import '../../core/library/library_service.dart';
import '../../core/providers/settings_provider.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/app_chip.dart';
import '../../shared/widgets/ascent_button.dart';
import '../../shared/widgets/ascent_sheet.dart';
import '../../shared/widgets/ascent_snack_bar.dart';
import '../../shared/widgets/thought_rich_text.dart';
import 'note_editor.dart';

/// Reading looks: page colour and ink.
enum ReaderTheme {
  paper('Paper', Color(0xFFFBF8F1), Color(0xFF2A2620)),
  sepia('Sepia', Color(0xFFF2E7D0), Color(0xFF3B3022)),
  night('Night', Color(0xFF14171C), Color(0xFFD9DCE2));

  const ReaderTheme(this.label, this.page, this.ink);
  final String label;
  final Color page, ink;
}

const _themeKey = 'library_reader_theme';
const _sizeKey = 'library_reader_size';

/// A book-like reader. Text (notes, Word, text files) is set in a serif
/// face on a paper page you can make larger or darker; Ascent remembers
/// where you stopped. PDFs open page by page and remember the page.
/// Reading time adds up while it is open.
class LibraryReader extends ConsumerStatefulWidget {
  const LibraryReader({super.key, required this.id});
  final String id;

  @override
  ConsumerState<LibraryReader> createState() => _LibraryReaderState();
}

class _LibraryReaderState extends ConsumerState<LibraryReader> {
  final _scroll = ScrollController();
  final _opened = DateTime.now();
  Timer? _save;
  bool _restored = false;
  bool _chrome = true;
  double _fraction = 0;
  int _page = 0, _pages = 0;
  late ReaderTheme _theme;
  late final LibraryService _lib = ref.read(libraryServiceProvider);
  late double _size;

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _theme = ReaderTheme.values.firstWhere(
      (t) => t.name == prefs.getString(_themeKey),
      orElse: () => ReaderTheme.paper,
    );
    _size = prefs.getDouble(_sizeKey) ?? 19;
    _scroll.addListener(_onScroll);
    _lib.opened(widget.id);
  }

  @override
  void dispose() {
    _save?.cancel();
    _flush();
    final minutes = DateTime.now().difference(_opened).inMinutes;
    _lib.addMinutes(widget.id, minutes);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final max = _scroll.position.maxScrollExtent;
    final f = max <= 0 ? 1.0 : (_scroll.offset / max).clamp(0.0, 1.0);
    if ((f - _fraction).abs() > .002) setState(() => _fraction = f);
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), _flush);
  }

  void _flush() {
    final lib = _lib;
    if (_pages > 0) {
      lib.saveProgress(widget.id, page: _page, pageCount: _pages);
    } else if (_restored) {
      lib.saveProgress(widget.id, position: _fraction);
    }
  }

  void _restore(LibraryItemRow item) {
    if (_restored) return;
    _restored = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      if (max <= 0) {
        // It all fits on one screen: reading it is reading all of it.
        setState(() => _fraction = 1);
        _flush();
        return;
      }
      _scroll.jumpTo((item.position * max).clamp(0.0, max));
    });
  }

  Future<void> _finish(LibraryItemRow item) async {
    AscentHaptics.lightImpact();
    await ref
        .read(libraryServiceProvider)
        .setStatus(item.id, LibraryStatus.done);
    if (mounted) {
      AscentSnackBar.applaud(context, message: 'Finished “${item.title}”');
    }
  }

  Future<void> _look() async {
    final prefs = ref.read(sharedPreferencesProvider);
    await showAscentSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final t = ctx.tokens;
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Reading look',
                  style: AscentTextStyles.homeTitle.copyWith(color: t.label),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final th in ReaderTheme.values)
                      AppChip(
                        key: ValueKey('reader_theme_${th.name}'),
                        label: th.label,
                        isSelected: _theme == th,
                        onTap: () {
                          setState(() => _theme = th);
                          set(() {});
                          prefs.setString(_themeKey, th.name);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    AscentButton.icon(
                      key: const ValueKey('reader_smaller'),
                      icon: AppIcons.remove,
                      tooltip: 'Smaller text',
                      onPressed: () {
                        setState(() => _size = (_size - 1).clamp(14, 30));
                        set(() {});
                        prefs.setDouble(_sizeKey, _size);
                      },
                    ),
                    Expanded(
                      child: Text(
                        'Text size ${_size.round()}',
                        textAlign: TextAlign.center,
                        style: AscentTextStyles.row.copyWith(color: t.label),
                      ),
                    ),
                    AscentButton.icon(
                      key: const ValueKey('reader_larger'),
                      icon: AppIcons.add,
                      tooltip: 'Larger text',
                      onPressed: () {
                        setState(() => _size = (_size + 1).clamp(14, 30));
                        set(() {});
                        prefs.setDouble(_sizeKey, _size);
                      },
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(libraryItemProvider(widget.id)).value;
    final t = context.tokens;
    if (item == null) {
      return Scaffold(backgroundColor: t.canvas);
    }
    final pdf = item.kind == LibraryKind.pdf.name;
    final done = item.status == LibraryStatus.done.name;
    final page = pdf ? t.canvas : _theme.page;
    final ink = pdf ? t.label : _theme.ink;

    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: [
          AscentButton.icon(
            key: const ValueKey('reader_back'),
            icon: AppIcons.arrowBack,
            tooltip: 'Back to Library',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.label.copyWith(color: ink),
            ),
          ),
          if (item.kind == LibraryKind.note.name)
            AscentButton.icon(
              key: const ValueKey('reader_edit'),
              icon: AppIcons.edit,
              tooltip: 'Edit note',
              onPressed: () => showNoteEditor(context, editing: item),
            ),
          if (!pdf)
            AscentButton.icon(
              key: const ValueKey('reader_look'),
              icon: AppIcons.formatSize,
              tooltip: 'Text size and page colour',
              onPressed: _look,
            ),
        ],
      ),
    );

    // Words left at about 230 a minute.
    final words = (item.body ?? '').split(RegExp(r'\s+')).length;
    final minutesLeft = ((1 - _fraction) * words / 230).ceil();
    final progress = pdf
        ? (_pages <= 1 ? 0.0 : _page / (_pages - 1))
        : _fraction;
    final footer = Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              minHeight: 3,
              color: t.action,
              backgroundColor: ink.withValues(alpha: .12),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  pdf
                      ? (_pages == 0
                            ? 'Opening…'
                            : 'Page ${_page + 1} of $_pages')
                      : '${(progress * 100).round()}%'
                            '${minutesLeft > 0 ? ' · $minutesLeft min left' : ''}',
                  key: const ValueKey('reader_progress'),
                  style: AscentTextStyles.meta.copyWith(
                    color: ink.withValues(alpha: .7),
                  ),
                ),
              ),
              if (done)
                Text(
                  'Finished',
                  style: AscentTextStyles.meta.copyWith(color: t.success),
                )
              else if (progress > .9)
                AscentButton.primary(
                  key: const ValueKey('reader_finish'),
                  label: 'Mark as finished',
                  icon: AppIcons.check,
                  compact: true,
                  onPressed: () => _finish(item),
                ),
            ],
          ),
        ],
      ),
    );

    Widget body;
    if (pdf) {
      final path = item.filePath;
      body = path == null || !File(path).existsSync()
          ? Center(
              child: Text(
                'This PDF is no longer on the phone.',
                style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
              ),
            )
          : PDFView(
              filePath: path,
              defaultPage: item.page ?? 0,
              backgroundColor: page,
              nightMode: Theme.of(context).brightness == Brightness.dark,
              onRender: (pages) => setState(() {
                _pages = pages ?? 0;
                _page = item.page ?? 0;
              }),
              onPageChanged: (p, total) {
                setState(() {
                  _page = p ?? 0;
                  _pages = total ?? _pages;
                });
                _save?.cancel();
                _save = Timer(const Duration(milliseconds: 600), _flush);
              },
            );
    } else {
      _restore(item);
      final paras = (item.body ?? '').split(RegExp(r'\n'));
      final style = TextStyle(
        fontFamily: 'SourceSerif4',
        fontSize: _size,
        height: 1.6,
        color: ink,
      );
      body = GestureDetector(
        onTap: () => setState(() => _chrome = !_chrome),
        child: Scrollbar(
          controller: _scroll,
          child: ListView.builder(
            key: const ValueKey('reader_text'),
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
            itemCount: paras.length + 1,
            itemBuilder: (_, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Text(
                    item.title,
                    style: style.copyWith(
                      fontSize: _size + 9,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                );
              }
              final line = paras[i - 1];
              if (line.trim().isEmpty) return SizedBox(height: _size * .6);
              return Padding(
                padding: EdgeInsets.only(bottom: _size * .5),
                child: ThoughtRichText(line, style: style),
              );
            },
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: page,
      body: SafeArea(
        child: Column(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              child: _chrome || pdf
                  ? bar
                  : const SizedBox(width: double.infinity),
            ),
            Expanded(child: body),
            footer,
          ],
        ),
      ),
    );
  }
}
