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

  // Realistic sizes for the result screen.
  @override
  Future<JobResult> run(String op, Map<String, Object?> args, {required String jobId, ProgressCallback? onProgress}) async {
    final r = await super.run(op, args, jobId: jobId, onProgress: onProgress);
    return JobResult(path: r.path, pages: 4, bytes: 1180000, before: op == 'compress' ? 3400000 : null);
  }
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
    tester.view.physicalSize = const Size(1080, 2160);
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
    await setup(tester);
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

  testWidgets('merge list', (tester) async {
    final (_, engine, dir) = await setup(tester);
    final files = <InputFile>[];
    for (final n in ['Invoice March.pdf', 'Invoice April.pdf', 'Receipts.pdf']) {
      final f = File('${dir.path}/$n');
      await tester.runAsync(() => f.writeAsBytes(List.filled(420000, 1)));
      files.add(InputFile(path: f.path, name: n, bytes: 420000 + n.length * 31000, mime: 'application/pdf'));
    }
    engine.nextPick.addAll(files);
    await tester.tap(find.text('Merge'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choose')));
    await settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('merge.png'));
  });

  testWidgets('organise pages', (tester) async {
    final (_, engine, dir) = await setup(tester);
    engine.pageCount = 6;
    final f = File('${dir.path}/Lease agreement.pdf');
    await tester.runAsync(() => f.writeAsBytes(List.filled(900000, 1)));
    engine.nextPick.add(InputFile(path: f.path, name: 'Lease agreement.pdf', bytes: 900000, mime: 'application/pdf'));
    await tester.scrollUntilVisible(find.text('Organise'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Organise'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choose')));
    await settle(tester);
    await tester.tap(find.byTooltip('Turn right').at(1));
    await settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('organise.png'));
  });
}
