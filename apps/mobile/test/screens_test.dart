import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:w3converter/app.dart';
import 'package:w3converter/engine/fake_engine.dart';
import 'package:w3converter/engine/pdf_engine.dart';
import 'package:w3converter/screens/reader_screen.dart';
import 'package:w3converter/screens/result_screen.dart';
import 'package:w3converter/state/app_state.dart';
import 'package:w3converter/state/library.dart';
import 'package:w3converter/tools/tools.dart';

void main() {
  late Directory dir;
  late FakeEngine engine;
  late AppState state;

  Future<void> start(
    WidgetTester tester, {
    UpdateInfo update = UpdateInfo.none,
    Map<String, Object> prefs = const {},
    bool authResult = true,
  }) async {
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues(prefs);
      dir = await Directory.systemTemp.createTemp('w3c');
      engine = FakeEngine(update: update)..authResult = authResult;
      state = AppState(
        engine: engine,
        library: Library(Directory('${dir.path}/W3Converter')),
        prefs: await SharedPreferences.getInstance(),
      );
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(W3App(state: state));
    // Let the shell's start-up work (file list, incoming files, update check) finish.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }

  Future<InputFile> pdf(String name) async {
    final f = File('${dir.path}/in/$name');
    await f.parent.create(recursive: true);
    await f.writeAsString('%PDF-1.7');
    return InputFile(path: f.path, name: name, bytes: 1000, mime: 'application/pdf');
  }

  Future<void> openTool(WidgetTester tester, String title) async {
    await tester.scrollUntilVisible(find.text(title), 200, scrollable: find.byType(Scrollable).first);
    // Bring the tile to the middle so the bottom bar does not cover it.
    Scrollable.ensureVisible(tester.element(find.text(title)), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
  }

  /// Taps, then gives real file work and the fake engine time to finish.
  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('home shows the scan button, all tools and the privacy line', (tester) async {
    await start(tester);
    expect(find.text('Scan a document'), findsOneWidget);
    expect(find.text('Works offline. Your files never leave this phone.'), findsOneWidget);
    for (final t in Tool.values) {
      await tester.scrollUntilVisible(find.text(t.title), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(t.title), findsOneWidget);
    }
    expect(find.byKey(const Key('update-card')), findsNothing);
  });

  testWidgets('a new Play version shows "Update the app", which starts the update', (tester) async {
    await start(tester, update: const UpdateInfo(available: true, priority: 2, flexible: true));
    expect(find.byKey(const Key('update-card')), findsOneWidget);
    expect(find.text('New version available'), findsOneWidget);
    await tester.tap(find.text('Update the app'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(engine.updateStarted, isTrue);
    expect(find.text('Downloading update…'), findsOneWidget);

    engine.emit(const EngineEvent(EngineEventKind.updateDownloaded));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    await tester.tap(find.text('Restart'));
    await tester.pump();
    expect(engine.updateCompleted, isTrue);
  });

  testWidgets('"Later" hides the update card', (tester) async {
    await start(tester, update: const UpdateInfo(available: true, flexible: true));
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.byKey(const Key('update-card')), findsNothing);
  });

  testWidgets('merge: pick two PDFs, merge, see the result', (tester) async {
    await start(tester);
    final a = await tester.runAsync(() => pdf('Invoice.pdf'));
    final b = await tester.runAsync(() => pdf('Receipt.pdf'));
    engine.nextPick.addAll([a!, b!]);

    await openTool(tester, 'Merge');
    await tapAndSettle(tester, find.byKey(const Key('choose')));
    expect(find.text('Invoice.pdf'), findsOneWidget);
    expect(find.text('Receipt.pdf'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const Key('start')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ResultScreen), findsOneWidget);
    expect(engine.runs.single.op, 'merge');
    expect(engine.runs.single.args['inputs'], [a.path, b.path]);
    expect((engine.runs.single.args['output'] as String).endsWith('/Invoice merged.pdf'), isTrue);
    expect(state.files.map((f) => f.name), contains('Invoice merged.pdf'));
  });

  testWidgets('protect: the two passwords must match', (tester) async {
    await start(tester);
    engine.nextPick.add((await tester.runAsync(() => pdf('Contract.pdf')))!);
    await openTool(tester, 'Protect');
    await tapAndSettle(tester, find.byKey(const Key('choose')));

    await tester.enterText(find.byKey(const Key('password')), 'secret1');
    await tester.enterText(find.byKey(const Key('password2')), 'secret2');
    await tapAndSettle(tester, find.byKey(const Key('start')));
    expect(find.text('The two passwords are not the same.'), findsOneWidget);
    expect(engine.runs, isEmpty);

    await tester.enterText(find.byKey(const Key('password2')), 'secret1');
    await tapAndSettle(tester, find.byKey(const Key('start')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.runs.single.op, 'protect');
    expect(engine.runs.single.args['password'], 'secret1');
    expect(find.text('Opening it now needs the password you chose.'), findsOneWidget);
  });

  testWidgets('a locked PDF sends the user to Unlock first', (tester) async {
    await start(tester);
    final locked = (await tester.runAsync(() => pdf('Bank statement.pdf')))!;
    engine.locked = {locked.path};
    engine.nextPick.add(locked);
    await openTool(tester, 'Compress');
    await tapAndSettle(tester, find.byKey(const Key('choose')));
    expect(find.textContaining('locked with a password'), findsOneWidget);
    await tapAndSettle(tester, find.text('Unlock it'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Type the password'), findsOneWidget);
  });

  testWidgets('split: a wrong page range is explained, a right one runs', (tester) async {
    await start(tester);
    engine.pageCount = 5;
    engine.nextPick.add((await tester.runAsync(() => pdf('Book.pdf')))!);
    await openTool(tester, 'Split');
    await tapAndSettle(tester, find.byKey(const Key('choose')));

    await tester.enterText(find.byKey(const Key('range')), '4-9');
    await tapAndSettle(tester, find.byKey(const Key('start')));
    expect(find.text('This file has 5 pages.'), findsWidgets);
    expect(engine.runs, isEmpty);

    await tester.enterText(find.byKey(const Key('range')), '2-3');
    await tapAndSettle(tester, find.byKey(const Key('start')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.runs.single.args['pages'], [
      {'index': 1, 'rotate': 0},
      {'index': 2, 'rotate': 0},
    ]);
    expect((engine.runs.single.args['output'] as String).endsWith('/Book pages 2-3.pdf'), isTrue);
  });

  testWidgets('a PDF opened from another app opens in the reader', (tester) async {
    await start(tester);
    engine.incoming.add((await tester.runAsync(() => pdf('Ticket.pdf')))!);
    engine.emit(const EngineEvent(EngineEventKind.incoming));
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(ReaderScreen), findsOneWidget);
    expect(find.text('Ticket.pdf'), findsOneWidget);
  });

  testWidgets('files: star, folder and search narrow the list', (tester) async {
    await start(tester);
    await tester.runAsync(() async {
      for (final n in ['Rent', 'Passport', 'Electricity bill']) {
        await File(await state.library.newPath(n)).writeAsString('%PDF-1.7');
      }
      await state.refreshFiles();
      final passport = state.files.firstWhere((f) => f.name == 'Passport.pdf');
      await state.setFavourite(passport, true);
      final folder = await state.createFolder('Bills');
      await state.moveToFolder(state.files.firstWhere((f) => f.name == 'Electricity bill.pdf'), folder);
      await state.setTags(passport, ['ID']);
    });
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Files')));
    await tester.pumpAndSettle();
    expect(find.text('Rent.pdf'), findsOneWidget);

    await tester.tap(find.textContaining('Favourites ·'));
    await tester.pumpAndSettle();
    expect(find.text('Passport.pdf'), findsOneWidget);
    expect(find.text('Rent.pdf'), findsNothing);

    await tester.ensureVisible(find.textContaining('Bills ·'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Bills ·'));
    await tester.pumpAndSettle();
    expect(find.text('Electricity bill.pdf'), findsOneWidget);
    expect(find.text('Passport.pdf'), findsNothing);

    await tester.ensureVisible(find.textContaining('All ·'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('All ·'));
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search')), 'id');
    await tester.pumpAndSettle();
    expect(find.text('Passport.pdf'), findsOneWidget);
    expect(find.text('Rent.pdf'), findsNothing);
  });

  Future<void> chooseOne(WidgetTester tester, String tool, String file) async {
    engine.nextPick.add((await tester.runAsync(() => pdf(file)))!);
    await openTool(tester, tool);
    await tapAndSettle(tester, find.byKey(const Key('choose')));
  }

  Future<void> runIt(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const Key('start')));
    await tapAndSettle(tester, find.byKey(const Key('start')));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('text from scan: Hindi choice is sent and the text can be copied', (tester) async {
    await start(tester);
    await chooseOne(tester, 'Text from scan', 'Scan.pdf');
    await tester.tap(find.text('Hindi'));
    await tester.pump();
    await runIt(tester);
    expect(engine.runs.single.op, 'ocr');
    expect(engine.runs.single.args['hindi'], isTrue);
    expect(find.byType(ResultScreen), findsOneWidget);
    expect(find.text('Hello from the scan'), findsOneWidget);
    expect(find.byKey(const Key('copy-text')), findsOneWidget);
  });

  testWidgets('privacy clean lists what it removed', (tester) async {
    await start(tester);
    await chooseOne(tester, 'Privacy clean', 'Photo report.pdf');
    await runIt(tester);
    expect(engine.runs.single.op, 'clean');
    expect(find.text('Document details: Author, Producer'), findsOneWidget);
  });

  testWidgets('watermark refuses letters the PDF font lacks, then runs', (tester) async {
    await start(tester);
    await chooseOne(tester, 'Watermark', 'Offer.pdf');
    await tester.enterText(find.byKey(const Key('watermark-text')), 'गोपनीय');
    await runIt(tester);
    expect(engine.runs, isEmpty);
    expect(find.textContaining('English letters'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('watermark-text')), 'DRAFT');
    await runIt(tester);
    expect(engine.runs.single.op, 'watermark');
    expect(engine.runs.single.args['text'], 'DRAFT');
  });

  testWidgets('page numbers: style, first number and cover page', (tester) async {
    await start(tester);
    await chooseOne(tester, 'Page numbers', 'Thesis.pdf');
    await tester.tap(find.text('Page 1 of 10'));
    await tester.enterText(find.byKey(const Key('number-start')), '3');
    await tester.ensureVisible(find.text('Leave the first page blank'));
    await tester.tap(find.text('Leave the first page blank'));
    await tester.pump();
    await runIt(tester);
    final args = engine.runs.single.args;
    expect((args['format'], args['start'], args['skipFirst']), ('page-n-of-total', 3, true));
  });

  testWidgets('fill form: only changed answers are sent', (tester) async {
    await start(tester);
    engine.form = const PdfForm(
      fields: [
        PdfFormField(name: 'name', label: 'Full name', kind: FormFieldKind.text, value: ''),
        PdfFormField(name: 'city', label: 'City', kind: FormFieldKind.text, value: 'Pune'),
        PdfFormField(name: 'agree', label: 'I agree', kind: FormFieldKind.check, value: false),
      ],
    );
    await chooseOne(tester, 'Fill form', 'Application.pdf');
    await tester.enterText(find.byKey(const Key('field-name')), 'Asha Rao');
    await tester.tap(find.text('I agree'));
    await tester.pump();
    await runIt(tester);
    expect(engine.runs.single.op, 'fill');
    expect(engine.runs.single.args['values'], {'name': 'Asha Rao', 'agree': true});
  });

  testWidgets('fill form: a PDF without fields is explained', (tester) async {
    await start(tester);
    await chooseOne(tester, 'Fill form', 'Letter.pdf');
    expect(find.textContaining('no boxes to fill in'), findsOneWidget);
  });

  testWidgets('redact: draw a box, then save', (tester) async {
    await start(tester);
    await chooseOne(tester, 'Redact', 'Statement.pdf');
    // Let the page picture load so the page can be measured.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    final page = find.byKey(const Key('redact-page'));
    expect(page, findsOneWidget);
    final topLeft = tester.getTopLeft(page);
    await tester.dragFrom(topLeft + const Offset(4, 4), const Offset(60, 30));
    await tester.pump();
    await runIt(tester);
    expect(engine.runs.single.op, 'redact');
    final boxes = engine.runs.single.args['boxes'] as List;
    expect(boxes, hasLength(1));
    expect((boxes.single as Map)['page'], 0);
  });

  testWidgets('app lock covers the app until unlocked', (tester) async {
    await start(tester, prefs: {'appLock': true}, authResult: false);
    await tester.pump();
    expect(find.byKey(const Key('lock-screen')), findsOneWidget);
    expect(engine.authCalls, 1);

    engine.authResult = true;
    await tester.tap(find.byKey(const Key('unlock-app')));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('lock-screen')), findsNothing);
    expect(engine.authCalls, 2);
  });
}
