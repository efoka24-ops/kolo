import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

/// Redemande le PIN après 5 minutes sans interaction (FR-007), application ouverte ou en arrière-plan.
class InactivityLock extends ConsumerStatefulWidget {
  const InactivityLock({super.key, required this.child, this.after = const Duration(minutes: 5)});
  final Widget child;
  final Duration after;
  @override
  ConsumerState<InactivityLock> createState() => _InactivityLockState();
}

class _InactivityLockState extends ConsumerState<InactivityLock> with WidgetsBindingObserver {
  Timer? _timer;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restart();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    _timer = Timer(widget.after, _lock);
  }

  void _lock() => ref.read(appLockProvider.notifier).lock();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Les minuteries sont suspendues en arrière-plan : on compare les heures au retour.
    if (state == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (state == AppLifecycleState.resumed && _pausedAt != null) {
      if (DateTime.now().difference(_pausedAt!).abs() >= widget.after) _lock();
      _pausedAt = null;
      _restart();
    }
  }

  @override
  Widget build(BuildContext context) =>
      Listener(behavior: HitTestBehavior.translucent, onPointerDown: (_) => _restart(), child: widget.child);
}
