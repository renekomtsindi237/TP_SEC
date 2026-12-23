import 'dart:async';
import 'dart:ui' show ImageFilter;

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
  Timer? _veilTimer;
  bool _veil = false;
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
    _veilTimer?.cancel();
    super.dispose();
  }

  void _resetIdle() {
    _idle?.cancel();
    _idle = Timer(widget.controller.inactivity, () {
      // Un écran système (sélecteur de fichiers, galerie, micro) est ouvert à la demande de l'utilisateur :
      // ce n'est pas de l'inactivité. On réarme au lieu de verrouiller.
      if (widget.controller.externalActive) {
        _resetIdle();
      } else {
        widget.controller.lock();
      }
    });
    // Voile de confidentialité : floute l'écran après une courte pause, avant le verrouillage complet.
    _veilTimer?.cancel();
    if (_veil) setState(() => _veil = false);
    final veilAfter = widget.controller.inactivity ~/ 3;
    _veilTimer = Timer(veilAfter, () {
      if (mounted && !widget.controller.externalActive) setState(() => _veil = true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Retour dans l'application (par exemple depuis le sélecteur de fichiers) : on enlève le voile.
    if (state == AppLifecycleState.resumed) _resetIdle();
    if (widget.controller.externalActive) return;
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
  Widget build(BuildContext context) => Listener(
        onPointerDown: _onPointer,
        child: Stack(children: [
          widget.child,
          if (_veil)
            Positioned.fill(
              child: ClipRect(
                child: BackdropFilter(
                  key: const Key('privacy-veil'),
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: const ColoredBox(color: Color(0xCC0F1B24)),
                ),
              ),
            ),
        ]),
      );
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
