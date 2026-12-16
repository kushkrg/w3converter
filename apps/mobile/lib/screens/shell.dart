import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../engine/pdf_engine.dart';
import '../state/app_state.dart';
import '../tools/tools.dart';
import 'files_screen.dart';
import 'home_screen.dart';
import 'reader_screen.dart';
import 'settings_screen.dart';
import 'tool_screen.dart';

/// Home, Files and Settings, plus the work done when the app opens: loading the file
/// list, taking files other apps sent, and asking Google Play about updates.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.navigatorKey});

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;
  late final AppState _state = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    _state.onIncoming = _takeIncoming;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _state.refreshFiles();
      _takeIncoming();
      _state.checkForUpdate();
    });
  }

  @override
  void dispose() {
    if (_state.onIncoming == _takeIncoming) _state.onIncoming = null;
    super.dispose();
  }

  Future<void> _takeIncoming() async {
    final List<InputFile> files;
    try {
      files = await _state.engine.takeIncoming();
    } on EngineException {
      return;
    }
    if (files.isEmpty) return;
    final nav = widget.navigatorKey.currentState;
    if (nav == null) return;
    final pdfs = files.where((f) => f.isPdf).toList();
    final images = files.where((f) => !f.isPdf).toList();
    if (images.isNotEmpty) {
      nav.push(MaterialPageRoute(builder: (_) => ToolScreen(tool: Tool.imagesToPdf, initial: images)));
    } else if (pdfs.length == 1) {
      nav.push(MaterialPageRoute(builder: (_) => ReaderScreen(file: pdfs.first)));
    } else if (pdfs.length > 1) {
      nav.push(MaterialPageRoute(builder: (_) => ToolScreen(tool: Tool.merge, initial: pdfs)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final pages = [
      HomeScreen(onSeeAllFiles: () => setState(() => _tab = 1)),
      const FilesScreen(),
      const SettingsScreen(),
    ];
    const destinations = [
      (icon: Icons.home_outlined, selected: Icons.home, label: 'Home'),
      (icon: Icons.folder_outlined, selected: Icons.folder, label: 'Files'),
      (icon: Icons.settings_outlined, selected: Icons.settings, label: 'Settings'),
    ];
    final body = IndexedStack(index: _tab, children: pages);

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              labelType: NavigationRailLabelType.all,
              destinations: [
                for (final d in destinations)
                  NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 960), child: body)),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          for (final d in destinations) NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: d.label),
        ],
      ),
    );
  }
}
