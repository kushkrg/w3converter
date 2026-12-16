import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/file_actions.dart';

/// Everything W3Converter has made, newest first.
class FilesScreen extends StatelessWidget {
  const FilesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Files')),
      body: SafeArea(
        child: !state.filesLoaded
            ? const Center(child: CircularProgressIndicator())
            : state.files.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const IconBadge(Icons.folder_open_outlined, size: 72),
                          const SizedBox(height: 16),
                          Text('No files yet', style: theme.textTheme.titleLarge),
                          const SizedBox(height: 6),
                          Text(
                            'PDFs you scan, merge, compress or sign are kept here, on this phone only.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: state.refreshFiles,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: state.files.length + 1,
                      itemBuilder: (context, i) {
                        if (i == state.files.length) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                            child: Text(
                              'These files are inside W3Converter. Use "Save to phone" to put a copy in Downloads or another folder.',
                              style: theme.textTheme.bodySmall,
                            ),
                          );
                        }
                        return FileRow(file: state.files[i]);
                      },
                    ),
                  ),
      ),
    );
  }
}
