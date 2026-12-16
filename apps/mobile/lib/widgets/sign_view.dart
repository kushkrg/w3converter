import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../theme/app_theme.dart';
import 'page_image.dart';
import 'signature_pad.dart';

/// Where the signature goes: page index and a box as fractions of the page as shown
/// on screen (top-left origin).
class SignPlacement {
  const SignPlacement({
    required this.signature,
    required this.page,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  final SignatureImage signature;
  final int page;
  final double x;
  final double y;
  final double w;
  final double h;
}

Future<File> _savedSignatureFile() async {
  final dir = await getApplicationSupportDirectory();
  return File('${dir.path}/signature/last.png');
}

/// Saves the signature so it can be used again next time (stays on the phone).
Future<File> storeSignature(SignatureImage s) async {
  final f = await _savedSignatureFile();
  await f.parent.create(recursive: true);
  await f.writeAsBytes(s.png, flush: true);
  return f;
}

class SignView extends StatefulWidget {
  const SignView({super.key, required this.path, required this.pageCount, required this.onChanged});

  final String path;
  final int pageCount;
  final ValueChanged<SignPlacement?> onChanged;

  @override
  State<SignView> createState() => _SignViewState();
}

class _SignViewState extends State<SignView> {
  SignatureImage? _signature;
  SignatureImage? _saved;
  late int _page = math.max(0, widget.pageCount - 1);
  final _aspects = <int, double>{};

  // Box position as fractions of the shown page.
  double _x = 0.55;
  double _y = 0.78;
  double _w = 0.34;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    try {
      final f = await _savedSignatureFile();
      if (!await f.exists()) return;
      final bytes = await f.readAsBytes();
      final image = await decodeImageFromList(bytes);
      final s = SignatureImage(bytes, image.width / image.height);
      image.dispose();
      if (mounted) setState(() => _saved = s);
    } catch (_) {}
  }

  Future<void> _create() async {
    final s = await createSignature(context);
    if (s == null) return;
    await storeSignature(s);
    _use(s);
  }

  void _use(SignatureImage s) {
    setState(() {
      _signature = s;
      _saved = s;
    });
    _report();
  }

  void _report() {
    final s = _signature;
    final aspect = _aspects[_page];
    if (s == null || aspect == null) {
      widget.onChanged(null);
      return;
    }
    // Box height as a fraction of the page height.
    final h = _w * aspect / s.aspect;
    widget.onChanged(SignPlacement(signature: s, page: _page, x: _x, y: _y, w: _w, h: h));
  }

  void _clamp() {
    final s = _signature;
    final aspect = _aspects[_page];
    if (s == null || aspect == null) return;
    _w = _w.clamp(0.08, 1.0);
    var h = _w * aspect / s.aspect;
    if (h > 1) {
      _w = s.aspect / aspect;
      h = 1;
    }
    _x = _x.clamp(0.0, 1 - _w);
    _y = _y.clamp(0.0, 1 - h);
  }

  void _goTo(int page) {
    setState(() => _page = page.clamp(0, widget.pageCount - 1));
    _report();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = W3Colors.of(context);
    final s = _signature;

    if (s == null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('Add your signature', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('Draw it with your finger or type your name. It is kept only on this phone.', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 20),
          FilledButton.icon(onPressed: _create, icon: const Icon(Icons.draw_outlined), label: const Text('Create signature')),
          if (_saved != null) ...[
            const SizedBox(height: 16),
            Text('Or use your last one', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _use(_saved!),
                child: Container(
                  height: 96,
                  color: Colors.white,
                  padding: const EdgeInsets.all(16),
                  child: Image.memory(_saved!.png),
                ),
              ),
            ),
          ],
        ],
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
          child: Row(
            children: [
              Expanded(child: Text('Drag the signature into place. Pull the corner to resize.', style: theme.textTheme.bodyMedium)),
              TextButton(onPressed: _create, child: const Text('Redo')),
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
              Text('Page ${_page + 1} of ${widget.pageCount}', style: theme.textTheme.titleSmall),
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
                final aspect = _aspects[_page];
                final dpr = MediaQuery.devicePixelRatioOf(context);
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
                          if (!mounted || _aspects[_page] != null) return;
                          setState(() {
                            _aspects[_page] = r.aspect;
                            _clamp();
                          });
                          _report();
                        },
                      ),
                    ),
                  );
                }
                final width = math.min(box.maxWidth, box.maxHeight * aspect);
                final height = width / aspect;
                final boxW = _w * width;
                final boxH = boxW / s.aspect;
                return Center(
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: PageImage(
                            path: widget.path,
                            page: _page,
                            width: math.min(1400, (width * dpr).round()),
                          ),
                        ),
                        Positioned(
                          left: _x * width,
                          top: _y * height,
                          width: boxW,
                          height: boxH,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (d) {
                              setState(() {
                                _x += d.delta.dx / width;
                                _y += d.delta.dy / height;
                                _clamp();
                              });
                              _report();
                            },
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(color: theme.colorScheme.primary, width: 1.5),
                                color: colors.tint.withValues(alpha: 0.25),
                              ),
                              child: Image.memory(s.png, fit: BoxFit.contain),
                            ),
                          ),
                        ),
                        Positioned(
                          left: _x * width + boxW - 16,
                          top: _y * height + boxH - 16,
                          width: 32,
                          height: 32,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (d) {
                              setState(() {
                                _w += d.delta.dx / width;
                                _clamp();
                              });
                              _report();
                            },
                            child: Center(
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primary,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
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
