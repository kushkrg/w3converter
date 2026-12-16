import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/shell.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';

class W3App extends StatelessWidget {
  W3App({super.key, required this.state});

  final AppState state;
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AppState>.value(
      value: state,
      child: Consumer<AppState>(
        builder: (context, s, _) => MaterialApp(
          title: 'W3Converter',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigatorKey,
          themeMode: s.themeMode,
          theme: buildTheme(Palette.light),
          darkTheme: buildTheme(Palette.dark),
          home: AppShell(navigatorKey: _navigatorKey),
        ),
      ),
    );
  }
}
