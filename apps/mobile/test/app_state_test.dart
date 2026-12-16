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

  Future<(AppState, FakeEngine)> make({UpdateInfo update = UpdateInfo.none, Map<String, Object> prefs = const {}}) async {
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
    final (state, engine) = await make(update: const UpdateInfo(available: true, priority: 1, flexible: true, immediate: true));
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
}
