import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';

/// Covers the app until the person unlocks it, when the app lock is on: at start, and
/// when they come back after the app was away for more than [timeout].
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child, this.timeout = const Duration(seconds: 60)});

  final Widget child;
  final Duration timeout;

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  late final AppState _state = context.read<AppState>();
  late bool _locked = _state.appLock;
  bool _asking = false;
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The fingerprint prompt itself can pause the app: ignore that.
    if (_asking) return;
    if (state == AppLifecycleState.paused) {
      _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (_state.appLock && !_locked && left != null && DateTime.now().difference(left) >= widget.timeout) {
        setState(() => _locked = true);
        _unlock();
      }
    }
  }

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    try {
      final ok = await _state.engine.authenticate('Unlock W3Converter');
      if (ok && mounted) setState(() => _locked = false);
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        ExcludeSemantics(excluding: _locked, child: IgnorePointer(ignoring: _locked, child: widget.child)),
        if (_locked)
          Positioned.fill(
            child: Material(
              key: const Key('lock-screen'),
              color: theme.scaffoldBackgroundColor,
              child: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset('assets/images/logo.png', width: 64, height: 64),
                        const SizedBox(height: 20),
                        Text('W3Converter is locked', style: theme.textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text(
                          'Use your fingerprint, face or screen lock to open it.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          key: const Key('unlock-app'),
                          onPressed: _unlock,
                          icon: const Icon(Icons.fingerprint),
                          label: const Text('Unlock'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
