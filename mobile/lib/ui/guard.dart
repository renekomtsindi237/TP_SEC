import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_controller.dart';

/// Protège le coffre : verrouille à la mise en arrière-plan, après inactivité, et sur
/// triple appui en haut de l'écran (sortie rapide). Le bouton « Quitter vite » fait la même chose.
class VaultGuard extends StatefulWidget {
  const VaultGuard({super.key, required this.controller, required this.child});
  final AppController controller;
  final Widget child;

  @override
  State<VaultGuard> createState() => _VaultGuardState();
}

class _VaultGuardState extends State<VaultGuard> with WidgetsBindingObserver {
  Timer? _idle;
  final List<DateTime> _taps = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resetIdle();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idle?.cancel();
    super.dispose();
  }

  void _resetIdle() {
    _idle?.cancel();
    _idle = Timer(widget.controller.inactivity, widget.controller.lock);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.hidden) {
      widget.controller.lock();
    }
  }

  void _onPointer(PointerDownEvent e) {
    _resetIdle();
    if (e.position.dy > 72) return;
    final now = DateTime.now();
    _taps
      ..removeWhere((t) => now.difference(t) > const Duration(milliseconds: 900))
      ..add(now);
    if (_taps.length >= 3) widget.controller.lock();
  }

  @override
  Widget build(BuildContext context) => Listener(onPointerDown: _onPointer, child: widget.child);
}

/// Bouton « Quitter vite », présent dans chaque barre d'application du coffre.
class QuickExitButton extends StatelessWidget {
  const QuickExitButton({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => IconButton(
        key: const Key('quick-exit'),
        tooltip: 'Quitter vite',
        icon: const Icon(Icons.close_rounded),
        onPressed: controller.lock,
      );
}
