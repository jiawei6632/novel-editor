part of 'main.dart';

enum _ReadingMode {
  horizontal('左右翻页', Icons.swap_horiz_rounded),
  vertical('上下翻页', Icons.swap_vert_rounded),
  scroll('上下滚动', Icons.view_stream_outlined);

  const _ReadingMode(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _ModeMenu extends StatelessWidget {
  const _ModeMenu({required this.mode, required this.onChanged});
  final _ReadingMode mode;
  final ValueChanged<_ReadingMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 384;
    return PopupMenuButton<_ReadingMode>(
      tooltip: '阅读方式',
      position: PopupMenuPosition.under,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: onChanged,
      itemBuilder: (_) => [
        const PopupMenuItem<_ReadingMode>(
          enabled: false,
          height: 34,
          child: Text('阅读方式', style: small),
        ),
        for (final option in _ReadingMode.values)
          PopupMenuItem<_ReadingMode>(
            value: option,
            child: Row(
              children: [
                Icon(option.icon, size: 22, color: green),
                space,
                Text(
                  option.label,
                  style: TextStyle(color: option == mode ? green : ink),
                ),
                const SizedBox(width: 22),
                if (option == mode)
                  const Icon(Icons.check_rounded, size: 19, color: green),
              ],
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(mode.icon, size: 22, color: green),
            const SizedBox(width: 4),
            Text(
              compact ? '模式' : mode.label,
              style: const TextStyle(color: green),
            ),
            const Icon(Icons.expand_more, size: 16, color: green),
          ],
        ),
      ),
    );
  }
}

// All offsets are UTF-16 positions in the original chapter, including line breaks.
List<int> pageBreaks(
  String text,
  Size area,
  TextStyle style,
  TextScaler scaler,
) {
  if (text.isEmpty) return [0, 0];
  final ends = <int>[0];
  for (final cluster in text.characters) {
    ends.add(ends.last + cluster.length);
  }
  final cuts = <int>[0];
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  );
  try {
    int start = 0, estimate = 256;
    while (start < ends.length - 1) {
      bool fits(int end) {
        painter.text = TextSpan(
          text: text.substring(ends[start], ends[end]),
          style: style,
        );
        painter.layout(maxWidth: area.width);
        return painter.height <= area.height;
      }

      int lo = start + 1, hi = (start + estimate).clamp(lo, ends.length - 1);
      while (hi < ends.length - 1 && fits(hi)) {
        lo = hi;
        hi = (start + 2 * (hi - start)).clamp(lo, ends.length - 1);
      }
      while (lo < hi) {
        final mid = (lo + hi + 1) ~/ 2;
        if (fits(mid)) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      estimate = lo - start + 8;
      if (lo < ends.length - 1) {
        // Prefer a nearby paragraph boundary and avoid starting on punctuation.
        final limit = start + ((lo - start) * .86).ceil();
        for (int k = lo; k >= limit; k--) {
          if (text[ends[k] - 1] == '\n') {
            lo = k;
            break;
          }
        }
        while (lo > start + 1 && '，。！？、；：”’）】》'.contains(text[ends[lo]])) {
          lo--;
        }
      }
      cuts.add(ends[lo]);
      start = lo;
    }
  } finally {
    painter.dispose();
  }
  return cuts;
}

class _Pages extends StatefulWidget {
  const _Pages({
    required super.key,
    required this.mode,
    required this.text,
    required this.size,
    required this.style,
    required this.scaler,
    required this.initialOffset,
    required this.onOffset,
    required this.render,
    this.previous,
    this.next,
  });
  final _ReadingMode mode;
  final String text;
  final Size size;
  final TextStyle style;
  final TextScaler scaler;
  final int initialOffset;
  final ValueChanged<int> onOffset;
  final Widget Function(int start, int end) render;
  final VoidCallback? previous, next;
  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  PointerDownEvent? touch;
  bool swiping = false;
  bool get vertical => widget.mode == _ReadingMode.vertical;
  double along(Offset delta) => vertical ? delta.dy : delta.dx;
  double across(Offset delta) => vertical ? delta.dx : delta.dy;

  // SelectableText competes with PageView for touch drags.
  // Observe a quick one-finger swipe, leaving long presses and mouse drags alone.
  void trackSwipe(PointerMoveEvent event) {
    final down = touch;
    if (down == null || down.pointer != event.pointer || swiping) return;
    final delta = event.position - down.position;
    if (event.timeStamp - down.timeStamp >= const Duration(milliseconds: 420) ||
        (across(delta).abs() > 24 &&
            across(delta).abs() > along(delta).abs())) {
      touch = null;
      return;
    }
    swiping =
        along(delta).abs() > 32 &&
        along(delta).abs() > 1.6 * across(delta).abs();
  }

  void finishSwipe(PointerUpEvent event) {
    final down = touch;
    touch = null;
    if (down == null || down.pointer != event.pointer || !swiping) return;
    final delta = event.position - down.position;
    if (along(delta).abs() >= 48 &&
        along(delta).abs() > 1.4 * across(delta).abs()) {
      turn(along(delta) < 0 ? 1 : -1);
    }
  }

  late final cuts = pageBreaks(
    widget.text,
    widget.size,
    widget.style,
    widget.scaler,
  );
  int get count => cuts.length - 1;
  late int index = cuts
      .lastIndexWhere((n) => n <= widget.initialOffset)
      .clamp(0, count - 1);
  late final controller = widget.mode == _ReadingMode.scroll
      ? null
      : PageController(initialPage: index, keepPage: false);
  @override
  void dispose() {
    controller?.dispose();
    super.dispose();
  }

  void turn(int delta) {
    final target = index + delta;
    if (target < 0) {
      widget.previous?.call();
      return;
    }
    if (target >= count) {
      widget.next?.call();
      return;
    }
    controller!.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == _ReadingMode.scroll) {
      return _ScrollingChapter(chapter: widget);
    }
    final first = index == 0, last = index == count - 1;
    return CallbackShortcuts(
      bindings: {
        SingleActivator(
          vertical ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowLeft,
        ): () =>
            turn(-1),
        SingleActivator(
          vertical
              ? LogicalKeyboardKey.arrowDown
              : LogicalKeyboardKey.arrowRight,
        ): () =>
            turn(1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => turn(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => turn(1),
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            Expanded(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) {
                  swiping = false;
                  touch = event.kind == PointerDeviceKind.touch && touch == null
                      ? event
                      : null;
                },
                onPointerMove: trackSwipe,
                onPointerCancel: (_) => touch = null,
                onPointerUp: finishSwipe,
                child: PageView.builder(
                  scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  controller: controller,
                  itemCount: count,
                  onPageChanged: (i) {
                    setState(() => index = i);
                    widget.onOffset(cuts[i]);
                  },
                  itemBuilder: (_, i) => Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: double.infinity,
                      child: widget.render(cuts[i], cuts[i + 1]),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 46,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 242),
                  child: Row(
                    children: [
                      TextButton(
                        onPressed: first && widget.previous == null
                            ? null
                            : () => turn(-1),
                        child: Text(
                          first && widget.previous != null
                              ? '‹ 上一章'
                              : vertical
                              ? '↑ 上一页'
                              : '‹ 上一页',
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: Text('${index + 1} / $count', style: small),
                        ),
                      ),
                      TextButton(
                        onPressed: last && widget.next == null
                            ? null
                            : () => turn(1),
                        child: Text(
                          last && widget.next != null
                              ? '下一章 ›'
                              : vertical
                              ? '下一页 ↓'
                              : '下一页 ›',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            LinearProgressIndicator(
              value: (index + 1) / count,
              minHeight: 2,
              backgroundColor: mint,
              color: green,
            ),
          ],
        ),
      ),
    );
  }
}

// Keep one selectable text span so a selection can cross any page boundary.
// Match the reader's typography to map scroll positions to chapter offsets.
class _ScrollingChapter extends StatefulWidget {
  const _ScrollingChapter({required this.chapter});
  final _Pages chapter;
  @override
  State<_ScrollingChapter> createState() => _ScrollingChapterState();
}

class _ScrollingChapterState extends State<_ScrollingChapter> {
  _Pages get chapter => widget.chapter;
  late final TextPainter layout;
  late final ScrollController controller;

  @override
  void initState() {
    super.initState();
    layout = TextPainter(
      text: TextSpan(text: chapter.text, style: chapter.style),
      textDirection: TextDirection.ltr,
      textScaler: chapter.scaler,
    )..layout(maxWidth: chapter.size.width);
    final anchor = TextPosition(
      offset: chapter.initialOffset.clamp(0, chapter.text.length),
    );
    final y = layout.getOffsetForCaret(anchor, Rect.zero).dy;
    controller = ScrollController(
      initialScrollOffset: y,
      keepScrollOffset: false,
    )..addListener(remember);
  }

  void remember() {
    final top = controller.offset;
    final pos = layout.getPositionForOffset(Offset(0, top + 1));
    chapter.onOffset(top <= 0 ? 0 : pos.offset);
  }

  @override
  void dispose() {
    controller.dispose();
    layout.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: controller,
    child: SingleChildScrollView(
      controller: controller,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          chapter.render(0, chapter.text.length),
          gap,
          const Divider(color: line),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: chapter.previous,
                child: const Text('‹ 上一章'),
              ),
              const Text('本章完', style: small),
              TextButton(onPressed: chapter.next, child: const Text('下一章 ›')),
            ],
          ),
        ],
      ),
    ),
  );
}
