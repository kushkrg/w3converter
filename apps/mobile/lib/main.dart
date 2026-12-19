import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'engine/native_engine.dart';
import 'state/app_state.dart';
import 'state/library.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _registerLicences();
  final prefs = await SharedPreferences.getInstance();
  // The app's private files folder: shared with other apps only through the FileProvider.
  final support = await getApplicationSupportDirectory();
  final library = Library(Directory('${support.path}/W3Converter'));
  final state = AppState(engine: NativeEngine(), library: library, prefs: prefs);
  runApp(W3App(state: state));
}

void _registerLicences() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Inter (font)'], await rootBundle.loadString('assets/licenses/Inter-OFL.txt'));
    yield LicenseEntryWithLineBreaks(
      ['Noto Sans Devanagari (font)'],
      await rootBundle.loadString('assets/licenses/NotoSansDevanagari-OFL.txt'),
    );
    yield const LicenseEntryWithLineBreaks(
      ['PdfBox-Android'],
      'Copyright Apache Software Foundation and Tom Roush.\n\n'
      'Licensed under the Apache License, Version 2.0. You may obtain a copy of the License at '
      'http://www.apache.org/licenses/LICENSE-2.0\n\n'
      'Unless required by applicable law or agreed to in writing, software distributed under the License '
      'is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND.',
    );
  });
}
