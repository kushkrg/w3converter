import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'page_image.dart';

/// A black box to burn into a page: page index and fractions of the page as shown
/// (top-left origin).
class RedactBox {
  const RedactBox(this.page, this.x, this.y, this.w, this.h);

  final int page;
  final double x;
  final double y;
  final double w;
  final double h;

  Map<String, Object?> toMap() => {'page': page, 'x': x, 'y': y, 'w': w, 'h': h};
}

/// Pages of a PDF on which the person draws black boxes with a finger.
class RedactView extends StatefulWidget {
  const RedactView({super.key, required this.path, required this.pageCount, required this.onChanged, this.header});

  final String path;
  final int pageCount;
  final ValueChanged<List<RedactBox>> onChanged;
  final Widget? header;

  @override
  State<RedactView> createState() => _RedactViewState();
}

class _RedactViewState extends State<RedactView> {
  int _page = 0;
  final _aspects = <int, double>{};
  final _boxes = <RedactBox>[];
  Offset? _start;
  Rect? _drawing;

  void _changed() => widget.onChanged(List.unmodifiable(_boxes));

  void _goTo(int page) => setState(() => _page = page.clamp(0, widget.pageCount - 1));

  Offset _fraction(Offset local, Size size) =>
      Offset((local.dx / size.width).clamp(0.0, 1.0), (local.dy / size.height).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onPage = _boxes.where((b) => b.page == _page).toList();
    return Column(
      children: [
        ?widget.header,
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Drag a finger over anything to hide. Tap a box to remove it.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              TextButton(
                onPressed: onPage.isEmpty
                    ? null
                    : () {
                        setState(() => _boxes.removeWhere((b) => b.page == _page));
                        _changed();
                      },
                child: const Text('Clear page'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous page',
                onPressed: _page > 0 ? () => _goTo(_page - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Flexible(
                child: Text(
                  'Page ${_page + 1} of ${widget.pageCount}'
                  '${_boxes.isEmpty ? '' : ' · ${_boxes.length} box${_boxes.length == 1 ? '' : 'es'}'}',
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: _page < widget.pageCount - 1 ? () => _goTo(_page + 1) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: LayoutBuilder(
              builder: (context, box) {
                final dpr = MediaQuery.devicePixelRatioOf(context);
                final aspect = _aspects[_page];
                if (aspect == null) {
                  return Center(
                    child: SizedBox(
                      width: math.min(box.maxWidth, box.maxHeight / 1.414),
                      child: PageImage(
                        key: ValueKey('measure$_page'),
                        path: widget.path,
                        page: _page,
                        width: math.min(1400, (box.maxWidth * dpr).round()),
                        onLoaded: (r) {
                          if (mounted && _aspects[_page] == null) setState(() => _aspects[_page] = r.aspect);
                        },
                      ),
                    ),
                  );
                }
                final width = math.min(box.maxWidth, box.maxHeight * aspect);
                final height = width / aspect;
                final size = Size(width, height);
                return Center(
                  child: SizedBox(
                    key: const Key('redact-page'),
                    width: width,
                    height: height,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (d) => setState(() {
                        _start = _fraction(d.localPosition, size);
                        _drawing = Rect.fromPoints(_start!, _start!);
                      }),
                      onPanUpdate: (d) {
                        final s = _start;
                        if (s == null) return;
                        setState(() => _drawing = Rect.fromPoints(s, _fraction(d.localPosition, size)));
                      },
                      onPanEnd: (_) {
                        final r = _drawing;
                        setState(() {
                          _start = null;
                          _drawing = null;
                          // Ignore accidental tiny boxes.
                          if (r != null && r.width * width > 8 && r.height * height > 6) {
                            _boxes.add(RedactBox(_page, r.left, r.top, r.width, r.height));
                          }
                        });
                        _changed();
                      },
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: PageImage(path: widget.path, page: _page, width: math.min(1400, (width * dpr).round())),
                          ),
                          for (final b in onPage)
                            Positioned(
                              left: b.x * width,
                              top: b.y * height,
                              width: b.w * width,
                              height: b.h * height,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() => _boxes.remove(b));
                                  _changed();
                                },
                                child: Container(
                                  color: Colors.black,
                                  alignment: Alignment.topRight,
                                  child: const Icon(Icons.close, color: Colors.white54, size: 14),
                                ),
                              ),
                            ),
                          if (_drawing != null)
                            Positioned(
                              left: _drawing!.left * width,
                              top: _drawing!.top * height,
                              width: _drawing!.width * width,
                              height: _drawing!.height * height,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.6),
                                  border: Border.all(color: theme.colorScheme.primary, width: 1.5),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
