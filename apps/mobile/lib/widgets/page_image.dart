import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../engine/pdf_engine.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

/// A rendered page and its size in pixels.
class PageRender {
  const PageRender(this.bytes, this.width, this.height);

  final Uint8List bytes;
  final int width;
  final int height;

  double get aspect => height == 0 ? 1.414 : width / height;
}

/// Keeps the most recent page pictures in memory so scrolling back is instant.
class PageCache {
  PageCache._();

  static const _limit = 80;
  static final _items = <String, PageRender>{};
  static final _pending = <String, Future<PageRender>>{};

  static Future<PageRender> get(PdfEngine engine, String path, int page, int width) {
    final key = '$path|$page|$width';
    final hit = _items.remove(key);
    if (hit != null) {
      _items[key] = hit;
      return Future.value(hit);
    }
    return _pending[key] ??= () async {
      try {
        final bytes = await engine.render(path, page, width);
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final render = PageRender(bytes, frame.image.width, frame.image.height);
        frame.image.dispose();
        _items[key] = render;
        if (_items.length > _limit) _items.remove(_items.keys.first);
        return render;
      } finally {
        _pending.remove(key);
      }
    }();
  }

  /// Drops pictures of a file that was changed or deleted.
  static void forget(String path) => _items.removeWhere((k, _) => k.startsWith('$path|'));
}

/// One page of a PDF, drawn by the phone. Shows a quiet placeholder until ready.
class PageImage extends StatelessWidget {
  const PageImage({
    super.key,
    required this.path,
    required this.page,
    this.width = 360,
    this.rotation = 0,
    this.fit = BoxFit.contain,
    this.onLoaded,
  });

  final String path;
  final int page;

  /// Width in device pixels to render at.
  final int width;

  /// Extra quarter-turns to show (organise preview), in degrees.
  final int rotation;
  final BoxFit fit;
  final void Function(PageRender render)? onLoaded;

  @override
  Widget build(BuildContext context) {
    final engine = context.read<AppState>().engine;
    final colors = W3Colors.of(context);
    return FutureBuilder<PageRender>(
      future: PageCache.get(engine, path, page, width),
      builder: (context, snap) {
        final render = snap.data;
        if (render == null) {
          return AspectRatio(
            aspectRatio: 1 / 1.414,
            child: DecoratedBox(
              decoration: BoxDecoration(color: colors.tint, borderRadius: BorderRadius.circular(4)),
              child: snap.hasError
                  ? Icon(
                      snap.error is EngineException && (snap.error as EngineException).error == EngineError.password
                          ? Icons.lock_outline
                          : Icons.broken_image_outlined,
                      color: colors.textSecondary,
                    )
                  : const SizedBox.shrink(),
            ),
          );
        }
        if (onLoaded != null) WidgetsBinding.instance.addPostFrameCallback((_) => onLoaded!(render));
        final turns = (rotation ~/ 90) % 4;
        final aspect = turns.isOdd ? 1 / render.aspect : render.aspect;
        return AspectRatio(
          aspectRatio: aspect,
          child: RotatedBox(
            quarterTurns: turns,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: colors.border),
                borderRadius: BorderRadius.circular(4),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Image.memory(render.bytes, fit: fit, gaplessPlayback: true, filterQuality: FilterQuality.medium),
              ),
            ),
          ),
        );
      },
    );
  }
}
