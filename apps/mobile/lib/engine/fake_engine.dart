import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'pdf_engine.dart';

/// A stand-in for the phone, used by tests. It writes small placeholder files so the
/// screens can be driven end to end without Android.
class FakeEngine implements PdfEngine {
  FakeEngine({this.pageCount = 4, this.locked = const {}, this.update = UpdateInfo.none});

  int pageCount;
  Set<String> locked;
  UpdateInfo update;

  final List<InputFile> nextPick = [];
  final List<InputFile> incoming = [];
  final List<({String op, Map<String, Object?> args})> runs = [];
  final List<String> shared = [];
  bool updateStarted = false;

  /// The form [formFields] returns.
  PdfForm form = const PdfForm(fields: []);

  bool lockAvailable = true;
  bool authResult = true;
  int authCalls = 0;
  bool updateCompleted = false;

  final _events = StreamController<EngineEvent>.broadcast();

  @override
  Stream<EngineEvent> get events => _events.stream;

  void emit(EngineEvent e) => _events.add(e);

  @override
  Future<List<InputFile>> pick({required bool images}) async {
    final out = List<InputFile>.of(nextPick);
    nextPick.clear();
    return out;
  }

  @override
  Future<InputFile?> scan() async => null;

  @override
  Future<List<InputFile>> takeIncoming() async {
    final out = List<InputFile>.of(incoming);
    incoming.clear();
    return out;
  }

  @override
  Future<bool> saveAs(String path, String name) async => true;

  @override
  Future<bool> share(List<String> paths) async {
    shared.addAll(paths);
    return true;
  }

  @override
  Future<bool> openWith(String path) async => true;

  @override
  Future<bool> openUrl(String url) async => true;

  @override
  Future<PdfInfo> info(String path) async {
    final isLocked = locked.contains(path);
    return PdfInfo(pages: isLocked ? -1 : pageCount, encrypted: isLocked, bytes: 1000);
  }

  @override
  Future<PdfForm> formFields(String path) async => form;

  @override
  Future<bool> canLockApp() async => lockAvailable;

  @override
  Future<bool> authenticate(String reason) async {
    authCalls++;
    return authResult;
  }

  // A small white page picture (10 × 14 pixels).
  static final _png = Uint8List.fromList([
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 10, 0, 0, 0, 14, 8, 2, 0, 0, 0, 153, 193, 26, 252, 0, 0, 0, 17, 73, 68, 65, 84, 120, 218, 99, 248, 143, 23, 48, 140, 74, 15, 54, 105, 0, 182, 108, 162, 108, 102, 253, 126, 158, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
  ]);

  @override
  Future<Uint8List> render(String path, int page, int width) async => _png;

  @override
  Future<JobResult> run(String op, Map<String, Object?> args, {required String jobId, ProgressCallback? onProgress}) async {
    runs.add((op: op, args: args));
    final input = args['input'] as String?;
    if (input != null && locked.contains(input) && op != 'unlock') {
      throw const EngineException(EngineError.password);
    }
    onProgress?.call(1, 1);
    final output = args['output'] as String;
    await File(output).parent.create(recursive: true);
    await File(output).writeAsString('%PDF-1.7 fake $op');
    final pages = switch (op) {
      'pages' => (args['pages'] as List).length,
      'images' || 'merge' => (args['inputs'] as List).length,
      _ => pageCount,
    };
    return JobResult(
      path: output,
      pages: pages,
      bytes: 600,
      before: op == 'compress' ? 1000 : null,
      text: op == 'ocr' ? 'Hello from the scan' : null,
      report: op == 'clean' ? const ['Document details: Author, Producer'] : const [],
    );
  }

  @override
  Future<void> cancel(String jobId) async {}

  @override
  Future<UpdateInfo> checkUpdate() async => update;

  @override
  Future<bool> startUpdate({required bool immediate}) async {
    updateStarted = true;
    return true;
  }

  @override
  Future<void> completeUpdate() async {
    updateCompleted = true;
  }
}
