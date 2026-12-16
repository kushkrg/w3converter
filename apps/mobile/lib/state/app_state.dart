import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/pdf_engine.dart';
import 'library.dart';

enum PageSize { a4, letter }

enum UpdateStage { none, available, downloading, downloaded }

/// App-wide settings, the list of finished files and Google Play update state.
class AppState extends ChangeNotifier {
  AppState({required this.engine, required this.library, required SharedPreferences prefs}) : _prefs = prefs {
    _themeMode = ThemeMode.values.byName(prefs.getString(_kTheme) ?? ThemeMode.system.name);
    _pageSize = PageSize.values.byName(prefs.getString(_kPageSize) ?? _defaultPageSize().name);
    _sub = engine.events.listen(_onEvent);
  }

  static const _kTheme = 'theme';
  static const _kPageSize = 'pageSize';
  static const _kUpdateDismissed = 'updateDismissedVersionDay';

  final PdfEngine engine;
  final Library library;
  final SharedPreferences _prefs;
  StreamSubscription<EngineEvent>? _sub;

  /// Set by the app shell: called when files are shared or opened into the app.
  void Function()? onIncoming;

  // ------------------------------------------------------------------ settings

  late ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;
  set themeMode(ThemeMode mode) {
    _themeMode = mode;
    _prefs.setString(_kTheme, mode.name);
    notifyListeners();
  }

  late PageSize _pageSize;
  PageSize get pageSize => _pageSize;
  set pageSize(PageSize size) {
    _pageSize = size;
    _prefs.setString(_kPageSize, size.name);
    notifyListeners();
  }

  /// US and Canada use Letter paper; everyone else uses A4.
  static PageSize _defaultPageSize() {
    final country = WidgetsBinding.instance.platformDispatcher.locale.countryCode?.toUpperCase();
    return country == 'US' || country == 'CA' ? PageSize.letter : PageSize.a4;
  }

  // ------------------------------------------------------------------ files

  List<SavedFile> _files = const [];
  List<SavedFile> get files => _files;
  bool _filesLoaded = false;
  bool get filesLoaded => _filesLoaded;

  Future<void> refreshFiles() async {
    _files = await library.list();
    _filesLoaded = true;
    notifyListeners();
  }

  Future<void> deleteFile(String path) async {
    await library.delete(path);
    await refreshFiles();
  }

  Future<String> renameFile(String path, String newName) async {
    final renamed = await library.rename(path, newName);
    await refreshFiles();
    return renamed;
  }

  // ------------------------------------------------------------------ updates

  UpdateInfo _update = UpdateInfo.none;
  UpdateInfo get update => _update;
  UpdateStage _updateStage = UpdateStage.none;
  UpdateStage get updateStage => _updateStage;
  double _updateProgress = 0;
  double get updateProgress => _updateProgress;
  bool _bannerHidden = false;

  /// Whether the home screen shows the update card.
  bool get showUpdateBanner =>
      !_bannerHidden && _updateStage != UpdateStage.none ||
      _updateStage == UpdateStage.downloaded;

  /// Asks Google Play whether a newer version exists. An important release
  /// (priority 4–5) opens Play's full-screen update straight away; anything else shows a
  /// card on the home screen with an "Update" button.
  Future<void> checkForUpdate({bool userAsked = false}) async {
    final info = await engine.checkUpdate();
    _update = info;
    if (info.downloaded) {
      _updateStage = UpdateStage.downloaded;
    } else if (info.inProgress) {
      _updateStage = UpdateStage.downloading;
    } else if (info.available) {
      _updateStage = UpdateStage.available;
      // "Later" hides the card for the rest of the day, unless the user asked.
      final today = DateTime.now().toIso8601String().substring(0, 10);
      _bannerHidden = !userAsked && _prefs.getString(_kUpdateDismissed) == today;
      if (info.priority >= 4 && info.immediate) {
        await engine.startUpdate(immediate: true);
      }
    } else {
      _updateStage = UpdateStage.none;
    }
    notifyListeners();
  }

  Future<void> startUpdate() async {
    final immediate = !_update.flexible && _update.immediate;
    final started = await engine.startUpdate(immediate: immediate);
    if (started && !immediate) {
      _updateStage = UpdateStage.downloading;
      _updateProgress = 0;
      notifyListeners();
    }
  }

  Future<void> installUpdate() => engine.completeUpdate();

  void hideUpdateBanner() {
    _bannerHidden = true;
    _prefs.setString(_kUpdateDismissed, DateTime.now().toIso8601String().substring(0, 10));
    notifyListeners();
  }

  void _onEvent(EngineEvent e) {
    switch (e.kind) {
      case EngineEventKind.incoming:
        onIncoming?.call();
      case EngineEventKind.updateProgress:
        _updateStage = UpdateStage.downloading;
        _updateProgress = e.total > 0 ? e.done / e.total : 0;
        notifyListeners();
      case EngineEventKind.updateDownloaded:
        _updateStage = UpdateStage.downloaded;
        _bannerHidden = false;
        notifyListeners();
      case EngineEventKind.updateFailed:
        _updateStage = _update.available ? UpdateStage.available : UpdateStage.none;
        notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
