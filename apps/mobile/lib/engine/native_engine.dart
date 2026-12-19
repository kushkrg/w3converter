import 'dart:async';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import 'pdf_engine.dart';

/// Talks to MainActivity.kt over the "w3c/engine" channel.
class NativeEngine implements PdfEngine {
  NativeEngine() {
    _channel.setMethodCallHandler(_fromPhone);
  }

  static const _channel = MethodChannel('w3c/engine');
  final _events = StreamController<EngineEvent>.broadcast();
  final _progress = <String, ProgressCallback>{};

  @override
  Stream<EngineEvent> get events => _events.stream;

  Future<Object?> _fromPhone(MethodCall call) async {
    final args = call.arguments;
    switch (call.method) {
      case 'progress':
        final m = args as Map<Object?, Object?>;
        _progress[m['job']]?.call((m['done'] as num).toInt(), (m['total'] as num).toInt());
      case 'incoming':
        _events.add(const EngineEvent(EngineEventKind.incoming));
      case 'updateDownloaded':
        _events.add(const EngineEvent(EngineEventKind.updateDownloaded));
      case 'updateProgress':
        final m = args as Map<Object?, Object?>;
        _events.add(EngineEvent(EngineEventKind.updateProgress, (m['done'] as num).toInt(), (m['total'] as num).toInt()));
      case 'updateFailed':
        _events.add(const EngineEvent(EngineEventKind.updateFailed));
    }
    return null;
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw EngineException(EngineException.fromCode(e.code), e.message);
    } on MissingPluginException {
      throw const EngineException(EngineError.unavailable);
    }
  }

  List<InputFile> _files(List<Object?>? list) =>
      (list ?? const []).whereType<Map<Object?, Object?>>().map(InputFile.fromMap).toList();

  @override
  Future<List<InputFile>> pick({required bool images}) async =>
      _files(await _call<List<Object?>>('pick', {'kind': images ? 'images' : 'pdf'}));

  @override
  Future<InputFile?> scan() async {
    final m = await _call<Map<Object?, Object?>>('scan');
    return m == null ? null : InputFile.fromMap(m);
  }

  @override
  Future<List<InputFile>> takeIncoming() async => _files(await _call<List<Object?>>('takeIncoming'));

  @override
  Future<bool> saveAs(String path, String name) async => await _call<bool>('saveAs', {'path': path, 'name': name}) ?? false;

  @override
  Future<bool> share(List<String> paths) async => await _call<bool>('share', {'paths': paths}) ?? false;

  @override
  Future<bool> openWith(String path) async => await _call<bool>('openWith', {'path': path}) ?? false;

  @override
  Future<bool> openUrl(String url) async => await _call<bool>('openUrl', {'url': url}) ?? false;

  @override
  Future<PdfInfo> info(String path) async {
    final m = await _call<Map<Object?, Object?>>('info', {'path': path}) ?? const {};
    return PdfInfo(
      pages: (m['pages'] as num?)?.toInt() ?? 0,
      encrypted: m['encrypted'] == true,
      bytes: (m['bytes'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<PdfForm> formFields(String path) async {
    final m = await _call<Map<Object?, Object?>>('fields', {'path': path}) ?? const {};
    return PdfForm(
      fields: [
        for (final f in (m['fields'] as List?) ?? const [])
          if (f is Map<Object?, Object?>) ?PdfFormField.fromMap(f),
      ],
      xfa: m['xfa'] == true,
    );
  }

  final _auth = LocalAuthentication();

  @override
  Future<bool> canLockApp() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Uint8List> render(String path, int page, int width) async =>
      await _call<Uint8List>('render', {'path': path, 'page': page, 'width': width}) ?? Uint8List(0);

  @override
  Future<JobResult> run(String op, Map<String, Object?> args, {required String jobId, ProgressCallback? onProgress}) async {
    if (onProgress != null) _progress[jobId] = onProgress;
    try {
      final m = await _call<Map<Object?, Object?>>('run', {'job': jobId, 'op': op, 'args': args});
      return JobResult.fromMap(m!);
    } finally {
      _progress.remove(jobId);
    }
  }

  @override
  Future<void> cancel(String jobId) => _call<void>('cancel', {'job': jobId});

  @override
  Future<UpdateInfo> checkUpdate() async {
    try {
      final m = await _call<Map<Object?, Object?>>('checkUpdate');
      return m == null ? UpdateInfo.none : UpdateInfo.fromMap(m);
    } on EngineException {
      return UpdateInfo.none;
    }
  }

  @override
  Future<bool> startUpdate({required bool immediate}) async =>
      await _call<bool>('startUpdate', {'immediate': immediate}) ?? false;

  @override
  Future<void> completeUpdate() => _call<void>('completeUpdate');
}
