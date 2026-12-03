import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/models.dart';
import '../data/models/period.dart';
import 'period_state.dart';
import 'providers.dart';
import 'workspaces.dart';

/// Recalcule la fenêtre avec l'heure qu'il est avant de rafraîchir.
///
/// `windowProvider` ne se recalcule que quand la période change : resté ouvert
/// d'un jour sur l'autre, « Aujourd'hui » gardait la fenêtre de la veille (et
/// « 7 jours » finissait un jour trop tôt), donc tirer pour rafraîchir
/// rechargeait fidèlement des chiffres périmés. Une fenêtre identique ne
/// notifie personne : seul le passage d'une heure, d'un jour ou d'un mois
/// change la clé des providers.
DateWindow? refreshedWindow(WidgetRef ref) {
  ref.invalidate(windowProvider);
  return ref.read(windowProvider);
}

/// Rafraîchit en place les stats du groupe affiché sur la fenêtre courante
/// (les autres périodes restent en cache), plus le direct. Accueil et bureau.
void refreshVisibleStats(WidgetRef ref) {
  final w = refreshedWindow(ref);
  if (w == null) return;
  for (final s in ref.read(visibleSitesProvider).value ?? const <Site>[]) {
    ref.invalidate(siteStatsProvider((s, w)));
    ref.invalidate(siteCompareVisitorsProvider((s, w)));
  }
  ref.invalidate(siteLiveProvider);
}
