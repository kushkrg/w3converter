import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../version.dart';
import '../widgets/common.dart';

const privacyPolicyUrl = 'https://games.codingcush.com/privacy/#w3converter';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _checking = false;

  Future<void> _checkUpdates() async {
    final state = context.read<AppState>();
    setState(() => _checking = true);
    await state.checkForUpdate(userAsked: true);
    if (!mounted) return;
    setState(() => _checking = false);
    if (state.updateStage == UpdateStage.none) {
      showMessage(context, 'You have the latest version.');
    } else {
      showMessage(context, 'A new version is available. See the card on Home.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final colors = W3Colors.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            const SectionLabel('Appearance'),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
              ],
              selected: {state.themeMode},
              showSelectedIcon: false,
              onSelectionChanged: (s) => state.themeMode = s.first,
            ),
            const SectionLabel('Paper size for pictures'),
            SegmentedButton<PageSize>(
              segments: const [
                ButtonSegment(value: PageSize.a4, label: Text('A4')),
                ButtonSegment(value: PageSize.letter, label: Text('US Letter')),
              ],
              selected: {state.pageSize},
              showSelectedIcon: false,
              onSelectionChanged: (s) => state.pageSize = s.first,
            ),
            const SectionLabel('Privacy'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.verified_user_outlined, color: colors.success),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'W3Converter works without the internet. It does not have permission to use it, '
                        'so your files cannot be uploaded anywhere. Everything happens on this phone.',
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('app-lock'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              secondary: const Icon(Icons.fingerprint),
              title: const Text('App lock'),
              subtitle: const Text('Ask for your fingerprint, face or screen lock to open W3Converter'),
              value: state.appLock,
              onChanged: (on) async {
                final problem = await state.setAppLock(on);
                if (problem != null && context.mounted) showMessage(context, problem);
              },
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.policy_outlined),
              title: const Text('Privacy policy'),
              trailing: const Icon(Icons.open_in_new, size: 20),
              onTap: () => state.engine.openUrl(privacyPolicyUrl),
            ),
            const SectionLabel('About'),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.system_update_outlined),
              title: const Text('Check for updates'),
              subtitle: Text('Version $appVersion'),
              trailing: _checking ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
              onTap: _checking ? null : _checkUpdates,
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: const Icon(Icons.description_outlined),
              title: const Text('Open-source licences'),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'W3Converter',
                applicationVersion: appVersion,
                applicationIcon: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Image.asset('assets/images/logo.png', width: 56, height: 56),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
