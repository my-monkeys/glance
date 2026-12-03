import 'dart:async';

import 'package:flutter/widgets.dart';

/// Minuterie de rafraîchissement d'un écran, qui rattrape aussi le retour de
/// l'app au premier plan.
///
/// Une `Timer.periodic` ne tourne pas app en arrière-plan : revenu sur l'app,
/// on attendait le tick suivant en regardant les chiffres de la veille. Au
/// retour, on rafraîchit donc tout de suite et on repart pour une période
/// entière, sauf si le dernier rafraîchissement est plus récent qu'une
/// période : sur le bureau, reprendre le focus de la fenêtre ne doit pas
/// relancer toutes les requêtes.
class RefreshTicker {
  RefreshTicker(this.every, this._onTick, {DateTime Function()? now})
      : _now = now ?? DateTime.now {
    _last = _now();
    _timer = _start();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  final Duration every;
  final VoidCallback _onTick;
  late Timer _timer;
  late final AppLifecycleListener _lifecycle;
  final DateTime Function() _now;
  late DateTime _last;

  Timer _start() => Timer.periodic(every, (_) => _fire());

  void _fire() {
    _last = _now();
    _onTick();
  }

  void _onResume() {
    if (_now().difference(_last) < every) return;
    _timer.cancel();
    _fire();
    _timer = _start();
  }

  void dispose() {
    _timer.cancel();
    _lifecycle.dispose();
  }
}
