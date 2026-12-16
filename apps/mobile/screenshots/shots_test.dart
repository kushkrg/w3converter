// Renders the main screens with the real fonts into screenshots/*.png for design review:
//   flutter test --update-goldens screenshots/shots_test.dart
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:w3converter/app.dart';
import 'package:w3converter/engine/fake_engine.dart';
import 'package:w3converter/engine/pdf_engine.dart';
import 'package:w3converter/state/app_state.dart';
import 'package:w3converter/state/library.dart';

class _Engine extends FakeEngine {
  _Engine({super.update});
  final page = File('screenshots/page.png').readAsBytesSync();
  @override
  Future<Uint8List> render(String path, int page, int width) async => this.page;
}

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await _font('Inter', ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-Medium.ttf', 'assets/fonts/Inter-SemiBold.ttf']);
    final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '/opt/tools/flutter';
    await _font('MaterialIcons', ['$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  Future<(AppState, _Engine, Directory)> setup(WidgetTester tester, {ThemeMode mode = ThemeMode.light, UpdateInfo update = UpdateInfo.none}) async {
    late AppState state;
    late _Engine engine;
    late Directory dir;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({'theme': mode.name, 'pageSize': 'a4'});
      dir = await Directory.systemTemp.createTemp('shots');
      final lib = Library(Directory('${dir.path}/W3Converter'));
      for (final n in ['Lease agreement signed', 'Scan 2026-12-14 09.12', 'Invoices merged']) {
        await File(await lib.newPath(n)).writeAsBytes(List.filled(240000 + n.length * 9000, 1));
      }
      engine = _Engine(update: update);
      state = AppState(engine: engine, library: lib, prefs: await SharedPreferences.getInstance());
    });
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(W3App(state: state));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return (state, engine, dir);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('home light', (tester) async {
    await setup(tester, update: const UpdateInfo(available: true, flexible: true, priority: 1));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('home_light.png'));
  });

  testWidgets('home dark', (tester) async {
    await setup(tester, mode: ThemeMode.dark);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('home_dark.png'));
  });

  testWidgets('compress options', (tester) async {
    final (_, engine, dir) = await setup(tester);
    final f = File('${dir.path}/Quarterly report.pdf');
    await tester.runAsync(() => f.writeAsBytes(List.filled(3400000, 1)));
    engine.nextPick.add(InputFile(path: f.path, name: 'Quarterly report.pdf', bytes: 3400000, mime: 'application/pdf'));
    await tester.scrollUntilVisible(find.text('Compress'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Compress'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choose')));
    await settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('compress.png'));
    await tester.tap(find.byKey(const Key('start')));
    await settle(tester);
    await settle(tester);
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('result.png'));
  });

  testWidgets('files and settings', (tester) async {
    await setup(tester, mode: ThemeMode.dark);
    await tester.tap(find.text('Files'));
    await settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('files_dark.png'));
    await tester.tap(find.text('Settings'));
    await settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('settings_dark.png'));
  });
}
