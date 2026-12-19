import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../engine/pdf_engine.dart';
import 'library.dart';
import 'organizer.dart';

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
  static const _kAppLock = 'appLock';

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

  /// Whether opening the app asks for the fingerprint, face or screen lock.
  bool get appLock => _prefs.getBool(_kAppLock) ?? false;

  /// Turns the app lock on or off after the person proves it is them.
  /// Returns a sentence to show when it could not be changed.
  Future<String?> setAppLock(bool on) async {
    if (on == appLock) return null;
    if (on && !await engine.canLockApp()) {
      return 'Set a screen lock or fingerprint in your phone settings first.';
    }
    final ok = await engine.authenticate(on ? 'Turn on app lock' : 'Turn off app lock');
    if (!ok) return null;
    await _prefs.setBool(_kAppLock, on);
    notifyListeners();
    return null;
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

  /// Folders, tags, favourites and "recently opened", kept next to the library folder.
  late final Organizer organizer = Organizer(
    File('${library.folder.parent.path}${Platform.pathSeparator}organizer.json'),
  );
  bool _organizerLoaded = false;
  int _refreshes = 0;

  Future<void> refreshFiles() async {
    // When two refreshes overlap, only the newest one's list is used.
    final mine = ++_refreshes;
    if (!_organizerLoaded) {
      // A few kilobytes at most: read it at once so nothing can change it half-loaded.
      organizer.loadSync();
      _organizerLoaded = true;
    }
    final files = await library.list();
    if (mine != _refreshes) return;
    _files = files;
    _filesLoaded = true;
    if (organizer.prune({for (final f in _files) f.name})) await _saveOrganizer();
    notifyListeners();
  }

  Future<void> deleteFile(String path) async {
    await library.delete(path);
    organizer.forget(_name(path));
    await _saveOrganizer();
    await refreshFiles();
  }

  Future<String> renameFile(String path, String newName) async {
    final renamed = await library.rename(path, newName);
    organizer.renamed(_name(path), _name(renamed));
    await _saveOrganizer();
    await refreshFiles();
    return renamed;
  }

  static String _name(String path) => path.substring(path.lastIndexOf(Platform.pathSeparator) + 1);

  Future<void> _saveOrganizer() async {
    try {
      await organizer.save();
    } on FileSystemException {
      // Organisation is a convenience: a failed write must not break the file action.
    }
  }

  Future<void> _organize(void Function() change) async {
    change();
    notifyListeners();
    await _saveOrganizer();
  }

  // ------------------------------------------------------------------ organiser

  FileMeta metaOf(SavedFile file) => organizer.of(file.name);

  /// Makes a folder (or finds the one with that name) and returns its name.
  Future<String?> createFolder(String name) async {
    String? made;
    await _organize(() => made = organizer.addFolder(name));
    return made;
  }

  Future<bool> renameFolder(String from, String to) async {
    var ok = false;
    await _organize(() => ok = organizer.renameFolder(from, to));
    return ok;
  }

  Future<void> deleteFolder(String name) => _organize(() => organizer.deleteFolder(name));

  Future<void> moveToFolder(SavedFile file, String? folder) => _organize(() => organizer.moveTo(file.name, folder));

  Future<void> setTags(SavedFile file, Iterable<String> tags) => _organize(() => organizer.setTags(file.name, tags));

  Future<void> setFavourite(SavedFile file, bool value) => _organize(() => organizer.setFavourite(file.name, value));

  Future<void> markOpened(SavedFile file) => _organize(() => organizer.markOpened(file.name, DateTime.now()));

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
      !_bannerHidden && _updateStage != UpdateStage.none || _updateStage == UpdateStage.downloaded;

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
