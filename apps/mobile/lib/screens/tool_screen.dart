import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../engine/pdf_engine.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../tools/tools.dart';
import '../util/format.dart';
import '../util/page_ranges.dart';
import '../widgets/common.dart';
import '../widgets/page_image.dart';
import '../widgets/redact_view.dart';
import '../widgets/sign_view.dart';
import 'result_screen.dart';

enum _Stage { pick, options, running }

/// One page in the organise list: which page of the original, turned how far.
class _PageItem {
  _PageItem(this.index);

  final int index;
  int rotate = 0;
}

/// Compression strengths: JPEG quality and the longest side a picture may keep.
const _compressLevels = [
  (title: 'Light', body: 'Best quality, smaller saving.', quality: 80, maxSide: 2400),
  (title: 'Balanced', body: 'Good for email and uploads.', quality: 60, maxSide: 1600),
  (title: 'Strong', body: 'Smallest file. Pictures look softer.', quality: 42, maxSide: 1100),
];

/// Where page numbers go, and how they read.
const _numberPositions = [
  (value: 'bottom-center', label: 'Bottom'),
  (value: 'bottom-right', label: 'Bottom right'),
  (value: 'top-right', label: 'Top right'),
];
const _numberFormats = [
  (value: 'n', label: '1'),
  (value: 'page-n', label: 'Page 1'),
  (value: 'n-of-total', label: '1 / 10'),
  (value: 'page-n-of-total', label: 'Page 1 of 10'),
];
const _watermarkColors = [(value: 'grey', label: 'Grey'), (value: 'red', label: 'Red'), (value: 'blue', label: 'Blue')];

/// Watermarks use the PDF's built-in font, which has Western European letters only.
bool watermarkTextOk(String text) => text.runes.every((r) => (r >= 0x20 && r <= 0x7E) || (r >= 0xA0 && r <= 0xFF));

const _margins = [(label: 'None', pt: 0.0), (label: 'Small', pt: 14.0), (label: 'Normal', pt: 32.0)];

/// Every tool runs through this screen: choose files → set options → run → result.
class ToolScreen extends StatefulWidget {
  const ToolScreen({super.key, required this.tool, this.initial = const []});

  final Tool tool;
  final List<InputFile> initial;

  @override
  State<ToolScreen> createState() => _ToolScreenState();
}

class _ToolScreenState extends State<ToolScreen> {
  Tool get tool => widget.tool;
  late final AppState _app = context.read<AppState>();
  PdfEngine get _engine => _app.engine;

  _Stage _stage = _Stage.pick;
  final _inputs = <InputFile>[];
  final _infos = <String, PdfInfo>{};
  bool _loading = false;
  String? _problem;
  bool _problemIsLock = false;
  String? _runError;

  // Running.
  final _jobIds = <String>[];
  int _done = 0;
  int _total = 0;
  int _part = 0;
  int _parts = 1;
  bool _cancelled = false;

  // Images to PDF.
  late String _imageSize = _app.pageSize.name;
  int _margin = 1;

  // Split.
  int _splitMode = 0;
  final _range = TextEditingController();
  String? _rangeError;
  int _every = 1;

  // Organise.
  List<_PageItem> _pages = [];

  // Compress.
  int _level = 1;

  // Protect / unlock.
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  bool _showPassword = false;
  String? _passwordError;

  // Sign.
  SignPlacement? _placement;

  // Text from scan.
  bool _hindi = false;

  // Fill form.
  PdfForm? _form;
  final _fieldText = <String, TextEditingController>{};
  final _answers = <String, Object?>{};
  bool _flatten = false;

  // Redact.
  List<RedactBox> _boxes = const [];

  // Page numbers.
  String _numPosition = 'bottom-center';
  String _numFormat = 'n';
  final _numStart = TextEditingController(text: '1');
  bool _skipFirst = false;
  String? _numError;

  // Watermark.
  final _wmText = TextEditingController(text: 'CONFIDENTIAL');
  double _wmOpacity = 0.25;
  double _wmScale = 0.6;
  bool _wmDiagonal = true;
  String _wmColor = 'grey';
  String? _wmError;

  PdfInfo? get _info => _inputs.isEmpty ? null : _infos[_inputs.first.path];

  @override
  void initState() {
    super.initState();
    if (widget.initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _add(widget.initial));
    }
  }

  @override
  void dispose() {
    _range.dispose();
    _password.dispose();
    _password2.dispose();
    _numStart.dispose();
    _wmText.dispose();
    for (final c in _fieldText.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------------ choosing files

  Future<void> _pick() async {
    try {
      final files = await _engine.pick(images: tool.input == InputKind.images);
      if (files.isNotEmpty) await _add(files);
    } on EngineException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  bool _isImage(InputFile f) =>
      f.mime.startsWith('image/') || RegExp(r'\.(jpe?g|png|webp|heic|heif|gif|bmp)$', caseSensitive: false).hasMatch(f.name);

  Future<void> _add(List<InputFile> files) async {
    final wanted = tool.input == InputKind.images ? files.where(_isImage).toList() : files.where((f) => f.isPdf).toList();
    if (wanted.length < files.length && mounted) {
      showMessage(context, tool.input == InputKind.images ? 'Only pictures can be used here.' : 'Only PDF files can be used here.');
    }
    if (wanted.isEmpty) return;

    if (tool.input == InputKind.images) {
      setState(() {
        _inputs.addAll(wanted);
        _stage = _Stage.options;
      });
      return;
    }

    setState(() => _loading = true);
    try {
      final chosen = tool.input == InputKind.onePdf ? [wanted.first] : wanted;
      for (final f in chosen) {
        _infos[f.path] = await _engine.info(f.path);
      }
      PdfForm? form;
      if (tool == Tool.fillForm && _infos[chosen.first.path]?.encrypted == false) {
        form = await _engine.formFields(chosen.first.path);
      }
      if (!mounted) return;
      setState(() {
        _problem = null;
        _problemIsLock = false;
        if (tool.input == InputKind.onePdf) {
          _inputs
            ..clear()
            ..add(chosen.first);
          final info = _infos[chosen.first.path]!;
          if (info.encrypted && tool != Tool.unlock) {
            _problem = 'This PDF is locked with a password. Remove the password first, then come back.';
            _problemIsLock = true;
            _stage = _Stage.pick;
          } else if (!info.encrypted && tool == Tool.unlock) {
            _problem = 'This PDF has no password, so there is nothing to unlock.';
            _stage = _Stage.pick;
          } else if (info.pages == 0) {
            _problem = 'This PDF has no pages.';
            _stage = _Stage.pick;
          } else if (tool == Tool.fillForm && (form == null || form.fields.isEmpty)) {
            _problem = form?.xfa == true
                ? 'This form is made with Adobe XFA, which only Adobe apps can fill.'
                : 'This PDF has no boxes to fill in. To write on any PDF, use Sign to add your signature.';
            _stage = _Stage.pick;
          } else {
            if (form != null) _setForm(form);
            _pages = [for (var i = 0; i < info.pages; i++) _PageItem(i)];
            _stage = _Stage.options;
          }
        } else {
          _inputs.addAll(chosen);
          _stage = _Stage.options;
        }
      });
    } on EngineException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setForm(PdfForm form) {
    for (final c in _fieldText.values) {
      c.dispose();
    }
    _fieldText.clear();
    _answers.clear();
    _form = form;
    for (final f in form.fields) {
      if (f.kind == FormFieldKind.text) _fieldText[f.name] = TextEditingController(text: f.value as String? ?? '');
    }
  }

  /// Only answers the person changed are written, so untouched fields stay exactly as they were.
  Map<String, Object?> _formValues() {
    final out = <String, Object?>{};
    for (final f in _form?.fields ?? const <PdfFormField>[]) {
      if (f.readOnly) continue;
      if (f.kind == FormFieldKind.text) {
        final t = _fieldText[f.name]!.text;
        if (t != (f.value as String? ?? '')) out[f.name] = t;
      } else if (_answers.containsKey(f.name)) {
        out[f.name] = _answers[f.name];
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ running

  String get _base => _inputs.isEmpty ? 'Document' : baseName(_inputs.first.name);

  /// The jobs this run needs: (op, args, output name). Null when the options are not valid.
  Future<List<(String, Map<String, Object?>, String)>?> _plan() async {
    final input = _inputs.isEmpty ? null : _inputs.first.path;
    final info = _info;
    switch (tool) {
      case Tool.imagesToPdf:
        return [
          (
            'images',
            {'inputs': [for (final f in _inputs) f.path], 'size': _imageSize, 'margin': _margins[_margin].pt, 'quality': 85},
            _inputs.length == 1 ? _base : 'Pictures ${_today()}',
          ),
        ];
      case Tool.merge:
        return [('merge', {'inputs': [for (final f in _inputs) f.path]}, '$_base merged')];
      case Tool.split:
        if (_splitMode == 0) {
          try {
            final pages = parsePageRanges(_range.text, info!.pages);
            setState(() => _rangeError = null);
            return [
              (
                'pages',
                {'input': input, 'pages': [for (final p in pages) {'index': p, 'rotate': 0}]},
                '$_base pages ${describePages(pages)}',
              ),
            ];
          } on FormatException catch (e) {
            setState(() => _rangeError = e.message);
            return null;
          }
        }
        final parts = splitEvery(info!.pages, _every);
        return [
          for (var i = 0; i < parts.length; i++)
            (
              'pages',
              {'input': input, 'pages': [for (final p in parts[i]) {'index': p, 'rotate': 0}]},
              _every == 1 ? '$_base page ${i + 1}' : '$_base part ${i + 1}',
            ),
        ];
      case Tool.organise:
        return [
          ('pages', {'input': input, 'pages': [for (final p in _pages) {'index': p.index, 'rotate': p.rotate}]}, '$_base edited'),
        ];
      case Tool.compress:
        final l = _compressLevels[_level];
        return [('compress', {'input': input, 'quality': l.quality, 'maxSide': l.maxSide}, '$_base compressed')];
      case Tool.protect:
        final p = _password.text;
        String? error;
        if (p.isEmpty) {
          error = 'Type a password.';
        } else if (p != _password2.text) {
          error = 'The two passwords are not the same.';
        }
        setState(() => _passwordError = error);
        if (error != null) return null;
        return [('protect', {'input': input, 'password': p}, '$_base locked')];
      case Tool.unlock:
        if (_password.text.isEmpty) {
          setState(() => _passwordError = 'Type the password of this PDF.');
          return null;
        }
        setState(() => _passwordError = null);
        return [('unlock', {'input': input, 'password': _password.text}, '$_base unlocked')];
      case Tool.ocr:
        return [('ocr', {'input': input, 'hindi': _hindi}, '$_base searchable')];
      case Tool.fillForm:
        return [('fill', {'input': input, 'values': _formValues(), 'flatten': _flatten}, '$_base filled')];
      case Tool.redact:
        if (_boxes.isEmpty) return null;
        return [('redact', {'input': input, 'boxes': [for (final b in _boxes) b.toMap()]}, '$_base redacted')];
      case Tool.clean:
        return [('clean', {'input': input}, '$_base clean')];
      case Tool.pageNumbers:
        final start = int.tryParse(_numStart.text.trim());
        setState(() => _numError = start == null || start < 0 || start > 99999 ? 'Type a number, such as 1.' : null);
        if (_numError != null) return null;
        return [
          (
            'numbers',
            {
              'input': input,
              'position': _numPosition,
              'format': _numFormat,
              'start': start,
              'skipFirst': _skipFirst,
              'size': 11.0,
            },
            '$_base numbered',
          ),
        ];
      case Tool.watermark:
        final text = _wmText.text.trim();
        String? error;
        if (text.isEmpty) {
          error = 'Type the words to show.';
        } else if (!watermarkTextOk(text)) {
          error = 'For now a watermark can use English letters, numbers and common signs only.';
        }
        setState(() => _wmError = error);
        if (error != null) return null;
        return [
          (
            'watermark',
            {
              'input': input,
              'text': text,
              'opacity': _wmOpacity,
              'scale': _wmScale,
              'diagonal': _wmDiagonal,
              'color': _wmColor,
            },
            '$_base watermarked',
          ),
        ];
      case Tool.sign:
        final pl = _placement;
        if (pl == null) return null;
        final tmp = await getTemporaryDirectory();
        final image = File('${tmp.path}/signature_${DateTime.now().millisecondsSinceEpoch}.png');
        await image.writeAsBytes(pl.signature.png);
        return [
          (
            'stamp',
            {'input': input, 'image': image.path, 'page': pl.page, 'x': pl.x, 'y': pl.y, 'w': pl.w, 'h': pl.h},
            '$_base signed',
          ),
        ];
    }
  }

  String _today() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}-${two(n.month)}-${two(n.day)}';
  }

  Future<void> _start() async {
    FocusScope.of(context).unfocus();
    final jobs = await _plan();
    if (jobs == null || !mounted) return;

    setState(() {
      _stage = _Stage.running;
      _runError = null;
      _cancelled = false;
      _parts = jobs.length;
      _part = 0;
      _done = 0;
      _total = 0;
    });

    final results = <JobResult>[];
    try {
      for (final (op, args, name) in jobs) {
        if (_cancelled) throw const EngineException(EngineError.cancelled);
        final id = newJobId();
        _jobIds.add(id);
        final output = await _app.library.newPath(name);
        // Reserve the name so the next part does not take it.
        await File(output).create(recursive: true);
        try {
          final r = await _engine.run(op, {...args, 'output': output}, jobId: id, onProgress: (d, t) {
            if (mounted) {
              setState(() {
                _done = d;
                _total = t;
              });
            }
          });
          results.add(r);
        } catch (_) {
          await _app.library.delete(output);
          rethrow;
        } finally {
          // The signature picture was only needed for this job.
          final image = args['image'];
          if (image is String) {
            try {
              await File(image).delete();
            } catch (_) {}
          }
        }
        if (mounted) setState(() => _part++);
      }
    } on EngineException catch (e) {
      for (final r in results) {
        await _app.library.delete(r.path);
      }
      if (!mounted) return;
      setState(() {
        _stage = _Stage.options;
        if (e.error == EngineError.cancelled) {
          showMessage(context, 'Stopped. Nothing was saved.');
        } else if (e.error == EngineError.password && tool == Tool.unlock) {
          _passwordError = 'That password is not right. Try again.';
        } else {
          _runError = e.message;
        }
      });
      return;
    } finally {
      _jobIds.clear();
    }

    await _app.refreshFiles();
    if (!mounted) return;

    // A compress that could not make the file smaller keeps nothing.
    if (tool == Tool.compress && results.length == 1) {
      final r = results.first;
      final before = r.before ?? _inputs.first.bytes;
      if (r.bytes >= before * 0.97) {
        await _app.deleteFile(r.path);
        if (!mounted) return;
        setState(() {
          _stage = _Stage.options;
          _runError = 'This PDF is already as small as it can get at this level. Nothing was saved. '
              'Try "Strong" for a bigger saving.';
        });
        return;
      }
    }

    await Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => ResultScreen(
        title: results.length == 1 ? 'Your PDF is ready' : '${results.length} PDFs are ready',
        results: results,
        before: tool == Tool.compress ? (results.first.before ?? _inputs.first.bytes) : null,
        passwordNote: tool == Tool.protect,
        note: switch (tool) {
          Tool.redact => 'Pages with black boxes are now pictures, so what was under the boxes is gone for good.',
          Tool.clean => results.first.report.isEmpty ? 'This PDF had nothing hidden to remove. The copy is clean.' : null,
          Tool.ocr => 'You can now search this PDF and select its text in any PDF app.',
          _ => null,
        },
      ),
    ));
  }

  Future<void> _cancel() async {
    setState(() => _cancelled = true);
    for (final id in List.of(_jobIds)) {
      await _engine.cancel(id);
    }
  }

  // ------------------------------------------------------------------ screens

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _stage != _Stage.running,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _stage == _Stage.running) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(tool.title)),
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: switch (_stage) {
              _Stage.pick => _pickStage(),
              _Stage.options => _optionsStage(),
              _Stage.running => _runningStage(),
            },
          ),
        ),
      ),
    );
  }

  Widget _pickStage() {
    final theme = Theme.of(context);
    final images = tool.input == InputKind.images;
    return ListView(
      key: const ValueKey('pick'),
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 24),
        Center(child: IconBadge(tool.icon, size: 80)),
        const SizedBox(height: 20),
        Text(tool.subtitle, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          'Done on this phone. Nothing is uploaded.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 28),
        if (_problem != null) ...[
          NoticeCard(
            icon: _problemIsLock ? Icons.lock_outline : Icons.info_outline,
            color: W3Colors.of(context).warning,
            text: _problem!,
            action: _problemIsLock
                ? FilledButton(
                    onPressed: () => Navigator.of(context).pushReplacement(
                      MaterialPageRoute(builder: (_) => ToolScreen(tool: Tool.unlock, initial: List.of(_inputs))),
                    ),
                    child: const Text('Unlock it'),
                  )
                : null,
          ),
          const SizedBox(height: 16),
        ],
        FilledButton.icon(
          key: const Key('choose'),
          onPressed: _loading ? null : _pick,
          icon: _loading
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
              : Icon(images ? Icons.add_photo_alternate_outlined : Icons.file_open_outlined),
          label: Text(switch (tool.input) {
            InputKind.images => 'Choose pictures',
            InputKind.manyPdfs => 'Choose PDFs',
            InputKind.onePdf => _problem == null ? 'Choose a PDF' : 'Choose another PDF',
          }),
        ),
      ],
    );
  }

  Widget _actionBar({required bool enabled}) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: W3Colors.of(context).border)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_runError != null) ...[
            Text(_runError!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 15)),
            const SizedBox(height: 10),
          ],
          FilledButton(key: const Key('start'), onPressed: enabled ? _start : null, child: Text(tool.action)),
        ],
      ),
    );
  }

  Widget _optionsStage() {
    final body = switch (tool) {
      Tool.imagesToPdf || Tool.merge => _orderedFiles(),
      Tool.organise => _organise(),
      Tool.redact => RedactView(
          path: _inputs.first.path,
          pageCount: _info!.pages,
          onChanged: (b) => setState(() => _boxes = b),
        ),
      Tool.fillForm => _formBody(),
      Tool.sign => SignView(
          path: _inputs.first.path,
          pageCount: _info!.pages,
          onChanged: (p) => setState(() => _placement = p),
        ),
      _ => ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [_fileHeader(), const SizedBox(height: 20), ..._simpleOptions()],
        ),
    };
    final enabled = switch (tool) {
      Tool.merge => _inputs.length >= 2 && _inputs.every((f) => _infos[f.path]?.encrypted != true),
      Tool.imagesToPdf => _inputs.isNotEmpty,
      Tool.organise => _pages.isNotEmpty,
      Tool.sign => _placement != null,
      Tool.redact => _boxes.isNotEmpty,
      _ => true,
    };
    return Column(
      key: const ValueKey('options'),
      children: [Expanded(child: body), _actionBar(enabled: enabled)],
    );
  }

  /// The chosen PDF: first page, name, pages and size, with a way to change it.
  Widget _fileHeader() {
    final f = _inputs.first;
    final info = _info;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              height: 64,
              child: info != null && !info.encrypted
                  ? PageImage(path: f.path, page: 0, width: 140, fit: BoxFit.cover)
                  : const IconBadge(Icons.lock_outline, size: 48),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.name, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(
                    [if (info != null && info.pages > 0) pagesLabel(info.pages), formatBytes(f.bytes)].join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            TextButton(onPressed: _pick, child: const Text('Change')),
          ],
        ),
      ),
    );
  }

  List<Widget> _simpleOptions() {
    final theme = Theme.of(context);
    final info = _info!;
    switch (tool) {
      case Tool.split:
        int? rangeCount;
        try {
          rangeCount = parsePageRanges(_range.text, info.pages).length;
        } on FormatException {
          rangeCount = null;
        }
        final parts = (info.pages / _every).ceil();
        return [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Choose pages')),
              ButtonSegment(value: 1, label: Text('Split into parts')),
            ],
            selected: {_splitMode},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _splitMode = s.first),
          ),
          const SizedBox(height: 20),
          if (_splitMode == 0) ...[
            TextField(
              key: const Key('range'),
              controller: _range,
              keyboardType: TextInputType.visiblePassword,
              decoration: InputDecoration(
                labelText: 'Pages to keep',
                hintText: 'For example 1-3, 5',
                errorText: _rangeError,
                helperText: 'This file has ${pagesLabel(info.pages)}.',
              ),
              onChanged: (_) => setState(() => _rangeError = null),
            ),
            const SizedBox(height: 16),
            if (rangeCount != null)
              Text('You will get one new PDF with ${pagesLabel(rangeCount)}.', style: theme.textTheme.bodyLarge),
          ] else ...[
            Text('Pages in each part', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.outlined(
                  tooltip: 'Fewer',
                  onPressed: _every > 1 ? () => setState(() => _every--) : null,
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(width: 64, child: Text('$_every', textAlign: TextAlign.center, style: theme.textTheme.titleLarge)),
                IconButton.outlined(
                  tooltip: 'More',
                  onPressed: _every < info.pages ? () => setState(() => _every++) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              parts == 1 ? 'That keeps the whole file in one part.' : 'You will get $parts PDFs.',
              style: theme.textTheme.bodyLarge,
            ),
          ],
        ];
      case Tool.compress:
        return [
          Text('How much smaller?', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          RadioGroup<int>(
            groupValue: _level,
            onChanged: (v) => setState(() => _level = v ?? 1),
            child: Column(
              children: [
                for (var i = 0; i < _compressLevels.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ChoiceCard(
                      selected: _level == i,
                      onTap: () => setState(() => _level = i),
                      title: _compressLevels[i].title + (i == 1 ? ' (recommended)' : ''),
                      body: _compressLevels[i].body,
                      leading: Radio<int>(value: i),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Text stays sharp. Only the pictures inside the PDF are made smaller.',
            style: theme.textTheme.bodyMedium,
          ),
        ];
      case Tool.protect:
        return [
          Text('Choose a password', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          _passwordField(_password, 'Password', key: const Key('password')),
          const SizedBox(height: 12),
          _passwordField(_password2, 'Type it again', key: const Key('password2'), error: _passwordError),
          const SizedBox(height: 16),
          NoticeCard(
            icon: Icons.info_outline,
            text: 'Keep this password safe. Nobody can open the file without it, and we cannot recover it.',
          ),
        ];
      case Tool.unlock:
        return [
          Text('Type the password', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          _passwordField(_password, 'Password', key: const Key('password'), error: _passwordError),
          const SizedBox(height: 12),
          Text(
            'You need the password to remove it. The new copy opens without one; the original stays locked.',
            style: theme.textTheme.bodyMedium,
          ),
        ];
      case Tool.ocr:
        return [
          Text('Which writing is in this PDF?', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('English and others')),
              ButtonSegment(value: true, label: Text('Hindi')),
            ],
            selected: {_hindi},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _hindi = s.first),
          ),
          const SizedBox(height: 16),
          Text(
            'W3Converter reads the words in scanned pages on this phone and adds them to the PDF, '
            'so you can search it and copy its text. The pages look exactly the same.',
            style: theme.textTheme.bodyMedium,
          ),
        ];
      case Tool.clean:
        return [
          Text('What gets removed', style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          for (final line in const [
            'Author, title, app name and dates saved in the file',
            'Hidden metadata (XMP)',
            'Camera, date and GPS location inside photos',
            'Attached files and scripts',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.remove_circle_outline, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(line, style: theme.textTheme.bodyLarge)),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Text('The pages look exactly the same. You get a clean copy; the original is not changed.', style: theme.textTheme.bodyMedium),
        ];
      case Tool.pageNumbers:
        return [
          Text('Where', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [for (final p in _numberPositions) ButtonSegment(value: p.value, label: Text(p.label))],
            selected: {_numPosition},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _numPosition = s.first),
          ),
          const SizedBox(height: 20),
          Text('Style', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in _numberFormats)
                ChoiceChip(
                  label: Text(f.label),
                  selected: _numFormat == f.value,
                  onSelected: (_) => setState(() => _numFormat = f.value),
                ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            key: const Key('number-start'),
            controller: _numStart,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: 'First number', errorText: _numError),
            onChanged: (_) {
              if (_numError != null) setState(() => _numError = null);
            },
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _skipFirst,
            onChanged: (v) => setState(() => _skipFirst = v),
            title: const Text('Leave the first page blank'),
            subtitle: const Text('For a cover page'),
          ),
        ];
      case Tool.watermark:
        return [
          TextField(
            key: const Key('watermark-text'),
            controller: _wmText,
            textCapitalization: TextCapitalization.characters,
            maxLength: 60,
            decoration: InputDecoration(labelText: 'Words to show', errorText: _wmError, errorMaxLines: 3),
            onChanged: (_) => setState(() => _wmError = null),
          ),
          const SizedBox(height: 8),
          _WatermarkPreview(
            text: _wmText.text.trim().isEmpty ? ' ' : _wmText.text.trim(),
            opacity: _wmOpacity,
            scale: _wmScale,
            diagonal: _wmDiagonal,
            color: switch (_wmColor) {
              'red' => const Color(0xFFD91A1A),
              'blue' => const Color(0xFF1A4DD9),
              _ => const Color(0xFF737373),
            },
          ),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Diagonal')),
              ButtonSegment(value: false, label: Text('Straight')),
            ],
            selected: {_wmDiagonal},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _wmDiagonal = s.first),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final c in _watermarkColors)
                ChoiceChip(label: Text(c.label), selected: _wmColor == c.value, onSelected: (_) => setState(() => _wmColor = c.value)),
            ],
          ),
          const SizedBox(height: 12),
          Text('Size', style: theme.textTheme.titleSmall),
          Slider(value: _wmScale, min: 0.3, max: 0.9, onChanged: (v) => setState(() => _wmScale = v)),
          Text('How see-through', style: theme.textTheme.titleSmall),
          Slider(value: _wmOpacity, min: 0.1, max: 0.6, onChanged: (v) => setState(() => _wmOpacity = v)),
        ];
      default:
        return const [];
    }
  }

  /// Fill form: one input for each field of the form.
  Widget _formBody() {
    final theme = Theme.of(context);
    final fields = _form?.fields ?? const <PdfFormField>[];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        _fileHeader(),
        const SizedBox(height: 16),
        Text(
          fields.length == 1 ? '1 box to fill in.' : '${fields.length} boxes to fill in.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        for (final f in fields) Padding(padding: const EdgeInsets.only(bottom: 12), child: _fieldEditor(f)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _flatten,
          onChanged: (v) => setState(() => _flatten = v),
          title: const Text('Lock the answers'),
          subtitle: const Text('They become part of the page and cannot be changed later.'),
        ),
      ],
    );
  }

  Widget _fieldEditor(PdfFormField f) {
    final label = f.label.isEmpty ? f.name : f.label;
    switch (f.kind) {
      case FormFieldKind.text:
        return TextField(
          key: Key('field-${f.name}'),
          controller: _fieldText[f.name],
          enabled: !f.readOnly,
          minLines: 1,
          maxLines: f.multiline ? 5 : 1,
          maxLength: f.maxLength > 0 ? f.maxLength : null,
          decoration: InputDecoration(labelText: label),
        );
      case FormFieldKind.check:
        return CheckboxListTile(
          key: Key('field-${f.name}'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _answers[f.name] as bool? ?? (f.value == true),
          onChanged: f.readOnly ? null : (v) => setState(() => _answers[f.name] = v ?? false),
          title: Text(label),
        );
      case FormFieldKind.radio:
      case FormFieldKind.choice:
        final values = f.kind == FormFieldKind.choice && f.optionValues.length == f.options.length ? f.optionValues : f.options;
        final current = (_answers[f.name] ?? f.value) as String?;
        return DropdownButtonFormField<String>(
          key: Key('field-${f.name}'),
          initialValue: values.contains(current) ? current : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            for (var i = 0; i < values.length; i++)
              DropdownMenuItem(value: values[i], child: Text(f.options[i], overflow: TextOverflow.ellipsis)),
          ],
          onChanged: f.readOnly ? null : (v) => setState(() => _answers[f.name] = v),
        );
    }
  }

  Widget _passwordField(TextEditingController c, String label, {Key? key, String? error}) {
    return TextField(
      key: key,
      controller: c,
      obscureText: !_showPassword,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        errorText: error,
        suffixIcon: IconButton(
          tooltip: _showPassword ? 'Hide password' : 'Show password',
          icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          onPressed: () => setState(() => _showPassword = !_showPassword),
        ),
      ),
      onChanged: (_) {
        if (_passwordError != null) setState(() => _passwordError = null);
      },
    );
  }

  /// Images to PDF and Merge: a list to put in order, with page settings for pictures.
  Widget _orderedFiles() {
    final theme = Theme.of(context);
    final images = tool == Tool.imagesToPdf;
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      buildDefaultDragHandles: false,
      header: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (images) ...[
              Text('Page size', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'a4', label: Text('A4')),
                  ButtonSegment(value: 'letter', label: Text('Letter')),
                  ButtonSegment(value: 'fit', label: Text('Fit picture')),
                ],
                selected: {_imageSize},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _imageSize = s.first),
              ),
              const SizedBox(height: 16),
              Text('Margin', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                segments: [for (var i = 0; i < _margins.length; i++) ButtonSegment(value: i, label: Text(_margins[i].label))],
                selected: {_margin},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _margin = s.first),
              ),
              const SizedBox(height: 20),
            ],
            Text(
              _inputs.length < 2 && !images
                  ? 'Add at least one more PDF.'
                  : 'Drag to change the order. ${images ? 'Each picture becomes a page.' : 'Files are joined top to bottom.'}',
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
      footer: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton.icon(
          onPressed: _loading ? null : _pick,
          icon: const Icon(Icons.add),
          label: Text(images ? 'Add pictures' : 'Add PDFs'),
        ),
      ),
      itemCount: _inputs.length,
      onReorder: (from, to) => setState(() {
        if (to > from) to--;
        _inputs.insert(to, _inputs.removeAt(from));
      }),
      itemBuilder: (context, i) {
        final f = _inputs[i];
        final info = _infos[f.path];
        final locked = info?.encrypted == true;
        return Padding(
          key: ObjectKey(f),
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_indicator)),
                  ),
                  SizedBox(
                    width: 44,
                    height: 56,
                    child: images
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Image.file(File(f.path), fit: BoxFit.cover, cacheWidth: 160),
                          )
                        : locked
                            ? const IconBadge(Icons.lock_outline, size: 44)
                            : PageImage(path: f.path, page: 0, width: 140, fit: BoxFit.cover),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                        Text(
                          locked
                              ? 'Locked. Unlock it before merging.'
                              : [if (info != null) pagesLabel(info.pages), formatBytes(f.bytes)].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(color: locked ? W3Colors.of(context).warning : null),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      _inputs.removeAt(i);
                      if (_inputs.isEmpty) _stage = _Stage.pick;
                    }),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Organise: every page in a list to drag, turn or remove.
  Widget _organise() {
    final theme = Theme.of(context);
    final total = _info!.pages;
    final changed = _pages.length != total || _pages.indexed.any((e) => e.$2.index != e.$1 || e.$2.rotate != 0);
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      buildDefaultDragHandles: false,
      header: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _fileHeader(),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Drag pages to reorder. Turn or remove any page.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                TextButton(
                  onPressed: changed ? () => setState(() => _pages = [for (var i = 0; i < total; i++) _PageItem(i)]) : null,
                  child: const Text('Reset'),
                ),
              ],
            ),
          ],
        ),
      ),
      itemCount: _pages.length,
      onReorder: (from, to) => setState(() {
        if (to > from) to--;
        _pages.insert(to, _pages.removeAt(from));
      }),
      itemBuilder: (context, i) {
        final p = _pages[i];
        return Padding(
          key: ObjectKey(p),
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.drag_indicator)),
                  ),
                  SizedBox(
                    width: 72,
                    height: 72,
                    child: Center(child: PageImage(path: _inputs.first.path, page: p.index, width: 200, rotation: p.rotate)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Page ${i + 1}', style: theme.textTheme.titleSmall),
                        if (p.index != i || p.rotate != 0)
                          Text(
                            [if (p.index != i) 'was page ${p.index + 1}', if (p.rotate != 0) 'turned ${p.rotate}°'].join(', '),
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Turn right',
                    icon: const Icon(Icons.rotate_right),
                    onPressed: () => setState(() => p.rotate = (p.rotate + 90) % 360),
                  ),
                  IconButton(
                    tooltip: 'Remove page',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _pages.length > 1 ? () => setState(() => _pages.removeAt(i)) : null,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _runningStage() {
    final theme = Theme.of(context);
    final fraction = _total > 0 ? (_part + _done / _total) / _parts : null;
    final detail = _parts > 1
        ? 'Part ${_part + 1} of $_parts'
        : (_total > 1 ? '${_done.clamp(0, _total)} of $_total' : 'This takes a moment for big files.');
    return Padding(
      key: const ValueKey('running'),
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: IconBadge(tool.icon, size: 72)),
          const SizedBox(height: 24),
          Text(_cancelled ? 'Stopping…' : 'Working on it…', textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(detail, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 24),
          LinearProgressIndicator(value: fraction, minHeight: 8, borderRadius: BorderRadius.circular(4)),
          const SizedBox(height: 32),
          Center(
            child: OutlinedButton(onPressed: _cancelled ? null : _cancel, child: const Text('Cancel')),
          ),
        ],
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.selected, required this.onTap, required this.title, required this.body, required this.leading});

  final bool selected;
  final VoidCallback onTap;
  final String title;
  final String body;
  final Widget leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = W3Colors.of(context);
    return Material(
      color: selected ? colors.tint : theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? theme.colorScheme.primary : colors.border, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 16, 10),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                    Text(body, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small page with the watermark on it, so the person sees the result before saving.
class _WatermarkPreview extends StatelessWidget {
  const _WatermarkPreview({
    required this.text,
    required this.opacity,
    required this.scale,
    required this.diagonal,
    required this.color,
  });

  final String text;
  final double opacity;
  final double scale;
  final bool diagonal;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 150,
        height: 212,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: W3Colors.of(context).border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final span = diagonal ? math.sqrt(box.maxWidth * box.maxWidth + box.maxHeight * box.maxHeight) : box.maxWidth;
            return Center(
              child: Transform.rotate(
                angle: diagonal ? -math.atan2(box.maxHeight, box.maxWidth) : 0,
                child: SizedBox(
                  width: span * scale,
                  child: FittedBox(
                    child: Text(
                      text,
                      style: TextStyle(fontWeight: FontWeight.bold, color: color.withValues(alpha: opacity)),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
