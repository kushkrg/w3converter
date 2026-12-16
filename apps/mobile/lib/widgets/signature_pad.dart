import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Blue-black, like a pen, on white paper (also in dark mode: it is a picture of ink).
const signatureInk = Color(0xFF1A2B5F);

/// A finished signature: a transparent PNG and its width ÷ height.
class SignatureImage {
  const SignatureImage(this.png, this.aspect);

  final Uint8List png;
  final double aspect;
}

/// Opens the "Draw / Type" sheet and returns the signature, or null if dismissed.
Future<SignatureImage?> createSignature(BuildContext context) {
  return showModalBottomSheet<SignatureImage>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _SignatureSheet(),
  );
}

class _SignatureSheet extends StatefulWidget {
  const _SignatureSheet();

  @override
  State<_SignatureSheet> createState() => _SignatureSheetState();
}

class _SignatureSheetState extends State<_SignatureSheet> {
  bool _typing = false;
  final _strokes = <List<Offset>>[];
  final _name = TextEditingController();
  bool _busy = false;

  bool get _empty => _typing ? _name.text.trim().isEmpty : _strokes.every((s) => s.isEmpty);

  Future<void> _done() async {
    setState(() => _busy = true);
    final image = _typing ? await _renderTyped(_name.text.trim()) : await _renderDrawn(_strokes);
    if (mounted) Navigator.pop(context, image);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = W3Colors.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Your signature', style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Draw'), icon: Icon(Icons.gesture)),
                  ButtonSegment(value: true, label: Text('Type'), icon: Icon(Icons.keyboard_outlined)),
                ],
                selected: {_typing},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _typing = s.first),
              ),
              const SizedBox(height: 16),
              Container(
                height: 200,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: _typing ? _typedPreview() : _drawArea(),
              ),
              if (_typing) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Type your name'),
                  onChanged: (_) => setState(() {}),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _empty
                          ? null
                          : () => setState(() {
                                _strokes.clear();
                                _name.clear();
                              }),
                      child: const Text('Clear'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _empty || _busy ? null : _done,
                      child: const Text('Use signature'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _drawArea() {
    return Stack(
      children: [
        Positioned(
          left: 24,
          right: 24,
          bottom: 48,
          child: Container(height: 1, color: const Color(0xFFD9D4C8)),
        ),
        if (_empty)
          const Center(child: Text('Sign here with your finger', style: TextStyle(color: Color(0xFF6B7680), fontSize: 15))),
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) => setState(() => _strokes.add([d.localPosition])),
            onPanUpdate: (d) => setState(() => _strokes.last.add(d.localPosition)),
            child: CustomPaint(painter: _InkPainter(_strokes)),
          ),
        ),
      ],
    );
  }

  Widget _typedPreview() {
    final text = _name.text.trim();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FittedBox(
          child: Text(
            text.isEmpty ? 'Your name' : text,
            style: TextStyle(
              fontFamily: 'Inter',
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w600,
              fontSize: 44,
              color: text.isEmpty ? const Color(0xFFB9C0C6) : signatureInk,
            ),
          ),
        ),
      ),
    );
  }
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) => paintStrokes(canvas, strokes, 3.2);

  @override
  bool shouldRepaint(_InkPainter old) => true;
}

void paintStrokes(Canvas canvas, List<List<Offset>> strokes, double width) {
  final paint = Paint()
    ..color = signatureInk
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke
    ..isAntiAlias = true;
  for (final s in strokes) {
    if (s.isEmpty) continue;
    if (s.length == 1) {
      canvas.drawCircle(s.first, width / 2, paint..style = PaintingStyle.fill);
      paint.style = PaintingStyle.stroke;
      continue;
    }
    // Smooth the line through the midpoints of the touch samples.
    final path = Path()..moveTo(s.first.dx, s.first.dy);
    for (var i = 1; i < s.length - 1; i++) {
      final mid = Offset((s[i].dx + s[i + 1].dx) / 2, (s[i].dy + s[i + 1].dy) / 2);
      path.quadraticBezierTo(s[i].dx, s[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(s.last.dx, s.last.dy);
    canvas.drawPath(path, paint);
  }
}

const _scale = 3.0;

Future<SignatureImage> _renderDrawn(List<List<Offset>> strokes) async {
  final points = strokes.expand((s) => s);
  var bounds = Rect.fromPoints(points.first, points.first);
  for (final p in points) {
    bounds = bounds.expandToInclude(Rect.fromLTWH(p.dx, p.dy, 0, 0));
  }
  bounds = bounds.inflate(6);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(_scale)
    ..translate(-bounds.left, -bounds.top);
  paintStrokes(canvas, strokes, 3.2);
  return _toPng(recorder, bounds.width, bounds.height);
}

Future<SignatureImage> _renderTyped(String name) async {
  final painter = TextPainter(
    text: TextSpan(
      text: name,
      style: const TextStyle(
        fontFamily: 'Inter',
        fontStyle: FontStyle.italic,
        fontWeight: FontWeight.w600,
        fontSize: 48,
        color: signatureInk,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final w = painter.width + 16;
  final h = painter.height + 8;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(_scale);
  painter.paint(canvas, const Offset(8, 4));
  return _toPng(recorder, w, h);
}

Future<SignatureImage> _toPng(ui.PictureRecorder recorder, double w, double h) async {
  final picture = recorder.endRecording();
  final image = await picture.toImage((w * _scale).ceil(), (h * _scale).ceil());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return SignatureImage(data!.buffer.asUint8List(), w / h);
}
