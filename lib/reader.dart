part of 'main.dart';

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

  // SelectableText competes with PageView for horizontal touch drags.
  // Observe a quick one-finger swipe, leaving long presses and mouse drags alone.
  void trackSwipe(PointerMoveEvent event) {
    final down = touch;
    if (down == null || down.pointer != event.pointer || swiping) return;
    final delta = event.position - down.position;
    if (event.timeStamp - down.timeStamp >= const Duration(milliseconds: 420) ||
        (delta.dy.abs() > 24 && delta.dy.abs() > delta.dx.abs())) {
      touch = null;
      return;
    }
    swiping = delta.dx.abs() > 32 && delta.dx.abs() > 1.6 * delta.dy.abs();
  }

  void finishSwipe(PointerUpEvent event) {
    final down = touch;
    touch = null;
    if (down == null || down.pointer != event.pointer || !swiping) return;
    final delta = event.position - down.position;
    if (delta.dx.abs() >= 48 && delta.dx.abs() > 1.4 * delta.dy.abs()) {
      turn(delta.dx < 0 ? 1 : -1);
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
  late final controller = PageController(initialPage: index, keepPage: false);
  @override
  void dispose() {
    controller.dispose();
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
    controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = index == 0, last = index == count - 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => turn(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => turn(1),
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
                          first && widget.previous != null ? '‹ 上一章' : '‹ 上一页',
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
                          last && widget.next != null ? '下一章 ›' : '下一页 ›',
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
