import 'dart:async';
import 'dart:typed_data';

/// A file the user handed to the app (picked, scanned or shared in). It is always a
/// private copy, so tools may read it freely.
class InputFile {
  const InputFile({required this.path, required this.name, required this.bytes, this.mime = '', this.pages});

  final String path;
  final String name;
  final int bytes;
  final String mime;
  final int? pages;

  bool get isPdf => mime == 'application/pdf' || name.toLowerCase().endsWith('.pdf');

  static InputFile fromMap(Map<Object?, Object?> m) => InputFile(
        path: m['path'] as String,
        name: m['name'] as String? ?? 'Document',
        bytes: (m['bytes'] as num?)?.toInt() ?? 0,
        mime: m['mime'] as String? ?? '',
        pages: (m['pages'] as num?)?.toInt(),
      );
}

class PdfInfo {
  const PdfInfo({required this.pages, required this.encrypted, required this.bytes});

  /// -1 when the file is locked and the page count cannot be read.
  final int pages;
  final bool encrypted;
  final int bytes;
}

/// What a tool produced: one new file.
class JobResult {
  const JobResult({
    required this.path,
    required this.pages,
    required this.bytes,
    this.before,
    this.text,
    this.report = const [],
  });

  final String path;
  final int pages;
  final int bytes;

  /// The input's size, for tools that report a saving (compress).
  final int? before;

  /// The words in the file, for OCR (so they can be copied).
  final String? text;

  /// Short lines about what was done, for example what the privacy cleaner removed.
  final List<String> report;

  static JobResult fromMap(Map<Object?, Object?> m) => JobResult(
        path: m['path'] as String,
        pages: (m['pages'] as num?)?.toInt() ?? 0,
        bytes: (m['bytes'] as num?)?.toInt() ?? 0,
        before: (m['before'] as num?)?.toInt(),
        text: m['text'] as String?,
        report: [for (final r in (m['report'] as List?) ?? const []) r.toString()],
      );
}

enum FormFieldKind { text, check, radio, choice }

/// One fillable box of a PDF form.
class PdfFormField {
  const PdfFormField({
    required this.name,
    required this.label,
    required this.kind,
    this.value,
    this.options = const [],
    this.optionValues = const [],
    this.multiline = false,
    this.readOnly = false,
    this.maxLength = -1,
  });

  /// The field's full name in the file: answers are sent back under it.
  final String name;
  final String label;
  final FormFieldKind kind;

  /// String for text, radio and choice; bool for check.
  final Object? value;

  /// What a radio or choice field shows.
  final List<String> options;

  /// What a choice field stores for each option (same order as [options]).
  final List<String> optionValues;
  final bool multiline;
  final bool readOnly;
  final int maxLength;

  static PdfFormField? fromMap(Map<Object?, Object?> m) {
    final kind = switch (m['type']) {
      'text' => FormFieldKind.text,
      'check' => FormFieldKind.check,
      'radio' => FormFieldKind.radio,
      'choice' => FormFieldKind.choice,
      _ => null,
    };
    if (kind == null) return null;
    List<String> strings(Object? l) => [for (final v in (l as List?) ?? const []) v.toString()];
    return PdfFormField(
      name: m['name'] as String? ?? '',
      label: m['label'] as String? ?? '',
      kind: kind,
      value: m['value'],
      options: strings(m['options']),
      optionValues: strings(m['values']),
      multiline: m['multiline'] == true,
      readOnly: m['readOnly'] == true,
      maxLength: (m['max'] as num?)?.toInt() ?? -1,
    );
  }
}

/// A PDF's form: its fields, and whether it is the kind W3Converter cannot fill (XFA).
class PdfForm {
  const PdfForm({required this.fields, this.xfa = false});

  final List<PdfFormField> fields;
  final bool xfa;
}

/// Why a job did not finish.
enum EngineError { password, cancelled, memory, badPdf, unavailable, failed }

class EngineException implements Exception {
  const EngineException(this.error, [this.detail]);

  final EngineError error;
  final String? detail;

  static EngineError fromCode(String code) => switch (code) {
        'password' => EngineError.password,
        'cancelled' => EngineError.cancelled,
        'memory' => EngineError.memory,
        'bad_pdf' => EngineError.badPdf,
        'unavailable' || 'scan_unavailable' => EngineError.unavailable,
        _ => EngineError.failed,
      };

  /// Plain words for the person using the app.
  String get message => switch (error) {
        EngineError.password => 'This file is locked with a password.',
        EngineError.cancelled => 'Stopped.',
        EngineError.memory => 'This file is too big for this phone to handle in one go.',
        EngineError.badPdf => 'This file looks damaged or is not a PDF.',
        EngineError.unavailable => detail ?? 'This is not available on this phone.',
        EngineError.failed => 'Something went wrong with this file.',
      };

  @override
  String toString() => 'EngineException($error, $detail)';
}

/// What Google Play says about a newer version of the app.
class UpdateInfo {
  const UpdateInfo({
    this.available = false,
    this.inProgress = false,
    this.downloaded = false,
    this.priority = 0,
    this.staleDays = -1,
    this.flexible = false,
    this.immediate = false,
  });

  final bool available;
  final bool inProgress;
  final bool downloaded;

  /// 0–5, set when the release is rolled out. 4 and 5 mean "important".
  final int priority;
  final int staleDays;
  final bool flexible;
  final bool immediate;

  static const none = UpdateInfo();

  static UpdateInfo fromMap(Map<Object?, Object?> m) => UpdateInfo(
        available: m['available'] == true,
        inProgress: m['inProgress'] == true,
        downloaded: m['downloaded'] == true,
        priority: (m['priority'] as num?)?.toInt() ?? 0,
        staleDays: (m['staleDays'] as num?)?.toInt() ?? -1,
        flexible: m['flexible'] == true,
        immediate: m['immediate'] == true,
      );
}

enum EngineEventKind { incoming, updateDownloaded, updateProgress, updateFailed }

class EngineEvent {
  const EngineEvent(this.kind, [this.done = 0, this.total = 0]);

  final EngineEventKind kind;
  final int done;
  final int total;
}

typedef ProgressCallback = void Function(int done, int total);

/// Everything the app asks the phone to do. [NativeEngine] does it for real;
/// [FakeEngine] stands in for it in tests.
abstract class PdfEngine {
  Stream<EngineEvent> get events;

  Future<List<InputFile>> pick({required bool images});
  Future<InputFile?> scan();
  Future<List<InputFile>> takeIncoming();

  Future<bool> saveAs(String path, String name);
  Future<bool> share(List<String> paths);
  Future<bool> openWith(String path);
  Future<bool> openUrl(String url);

  Future<PdfInfo> info(String path);

  /// The fillable fields of a PDF form.
  Future<PdfForm> formFields(String path);
  Future<Uint8List> render(String path, int page, int width);

  /// Runs one tool. Throws [EngineException].
  Future<JobResult> run(String op, Map<String, Object?> args, {required String jobId, ProgressCallback? onProgress});
  Future<void> cancel(String jobId);

  /// Whether the phone has a screen lock or fingerprint the app lock can use.
  Future<bool> canLockApp();

  /// Asks for the fingerprint, face or screen lock. True when the person passed.
  Future<bool> authenticate(String reason);

  Future<UpdateInfo> checkUpdate();
  Future<bool> startUpdate({required bool immediate});
  Future<void> completeUpdate();
}

int _jobCounter = 0;

String newJobId() => 'job${DateTime.now().microsecondsSinceEpoch}_${_jobCounter++}';
