import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:w3converter/engine/fake_engine.dart';
import 'package:w3converter/engine/pdf_engine.dart';
import 'package:w3converter/state/app_state.dart';
import 'package:w3converter/state/library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(AppState, FakeEngine)> make({
    UpdateInfo update = UpdateInfo.none,
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final engine = FakeEngine(update: update);
    final dir = await Directory.systemTemp.createTemp('w3c');
    final state = AppState(engine: engine, library: Library(dir), prefs: await SharedPreferences.getInstance());
    return (state, engine);
  }

  test('settings are remembered', () async {
    final (state, _) = await make();
    state.themeMode = ThemeMode.dark;
    state.pageSize = PageSize.letter;
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme'), 'dark');
    expect(prefs.getString('pageSize'), 'letter');
  });

  test('no update: no card', () async {
    final (state, engine) = await make();
    await state.checkForUpdate();
    expect(state.updateStage, UpdateStage.none);
    expect(state.showUpdateBanner, isFalse);
    expect(engine.updateStarted, isFalse);
  });

  test('ordinary update shows the card and does not force anything', () async {
    final (state, engine) = await make(
      update: const UpdateInfo(available: true, priority: 1, flexible: true, immediate: true),
    );
    await state.checkForUpdate();
    expect(state.updateStage, UpdateStage.available);
    expect(state.showUpdateBanner, isTrue);
    expect(engine.updateStarted, isFalse);
  });

  test('important update (priority 4+) opens the Play update straight away', () async {
    final (state, engine) = await make(update: const UpdateInfo(available: true, priority: 5, immediate: true));
    await state.checkForUpdate();
    expect(engine.updateStarted, isTrue);
  });

  test('"Later" hides the card for the day; asking again shows it', () async {
    final (state, _) = await make(update: const UpdateInfo(available: true, flexible: true));
    await state.checkForUpdate();
    state.hideUpdateBanner();
    expect(state.showUpdateBanner, isFalse);
    await state.checkForUpdate();
    expect(state.showUpdateBanner, isFalse);
    await state.checkForUpdate(userAsked: true);
    expect(state.showUpdateBanner, isTrue);
  });

  test('a downloaded update always shows Restart', () async {
    final (state, engine) = await make(update: const UpdateInfo(available: true, flexible: true));
    await state.checkForUpdate();
    await state.startUpdate();
    expect(state.updateStage, UpdateStage.downloading);
    state.hideUpdateBanner();
    engine.emit(const EngineEvent(EngineEventKind.updateDownloaded));
    await Future<void>.delayed(Duration.zero);
    expect(state.updateStage, UpdateStage.downloaded);
    expect(state.showUpdateBanner, isTrue);
    await state.installUpdate();
    expect(engine.updateCompleted, isTrue);
  });

  test('organiser: favourites, folders and tags follow a rename and go with a delete', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp('w3c');
    final library = Library(Directory('${dir.path}/W3Converter'));
    final state = AppState(engine: FakeEngine(), library: library, prefs: await SharedPreferences.getInstance());
    final a = await library.newPath('Rent');
    await File(a).writeAsString('%PDF');
    final b = await library.newPath('Bill');
    await File(b).writeAsString('%PDF');
    await state.refreshFiles();
    SavedFile named(String n) => state.files.firstWhere((f) => f.name == n);

    final folder = await state.createFolder('Home');
    await state.moveToFolder(named('Rent.pdf'), folder);
    await state.setFavourite(named('Rent.pdf'), true);
    await state.setTags(named('Rent.pdf'), ['2026']);
    await state.setFavourite(named('Bill.pdf'), true);

    await state.renameFile(a, 'Rent December');
    final m = state.metaOf(named('Rent December.pdf'));
    expect((m.folder, m.favourite), ('Home', true));
    expect(m.tags, {'2026'});

    await state.deleteFile(b);
    expect(state.organizer.of('Bill.pdf').isEmpty, isTrue);
    expect(File('${dir.path}/organizer.json').existsSync(), isTrue);
    await dir.delete(recursive: true);
  });

  test('app lock needs a screen lock and a successful check', () async {
    final (state, engine) = await make();
    engine.lockAvailable = false;
    expect(await state.setAppLock(true), isNotNull);
    expect(state.appLock, isFalse);

    engine.lockAvailable = true;
    engine.authResult = false;
    expect(await state.setAppLock(true), isNull);
    expect(state.appLock, isFalse);

    engine.authResult = true;
    await state.setAppLock(true);
    expect(state.appLock, isTrue);
    await state.setAppLock(false);
    expect(state.appLock, isFalse);
    expect(engine.authCalls, 3);
  });
}
