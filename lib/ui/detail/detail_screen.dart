import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/predict.dart';
import '../../l10n/l10n.dart';
import '../../data/models/models.dart';
import '../../data/providers/analytics_provider.dart';
import '../../data/models/period.dart';
import '../../state/home_data.dart';
import '../../state/indicators.dart';
import '../../state/metrics_sources.dart';
import '../../state/metric_sections.dart';
import '../../state/period_state.dart';
import '../../state/providers.dart';
import '../../state/refresh.dart';
import '../../state/settings.dart';
import '../../theme/motion.dart';
import '../../theme/palette.dart';
import '../../theme/type.dart';
import '../dashboards/indicators_tab.dart';
import '../settings/settings_labels.dart';
import '../widgets/chart_util.dart';
import '../widgets/custom_range_picker.dart';
import '../widgets/common.dart';
import '../widgets/day_nav.dart';
import '../widgets/events_chart.dart';
import '../widgets/glance_chart.dart';
import '../widgets/motion.dart';
import '../widgets/pulse_dot.dart';
import '../widgets/period_controls.dart';
import '../widgets/refresh_ticker.dart';
import 'metric_sections.dart';

class DetailScreen extends ConsumerStatefulWidget {
  const DetailScreen({super.key, required this.site, this.embedded = false});
  final Site site;

  /// Intégré dans le panneau central du desktop (master-détail) : pas de bouton
  /// retour (la sélection se fait dans la liste de gauche).
  final bool embedded;

  @override
  ConsumerState<DetailScreen> createState() => _DetailScreenState();
}

enum _DetailTab { overview, events, indicators }

class _DetailScreenState extends ConsumerState<DetailScreen> {
  _DetailTab _tab = _DetailTab.overview;
  late final RefreshTicker _ticker;

  // Cache anti-flash : garde les dernières stats affichées pendant un
  // rechargement en fond de la même fenêtre.
  SiteStats? _lastStats;
  DateWindow? _lastStatsWindow;

  /// Gardé en champ : `ref` n'est plus utilisable dans [dispose].
  late final FetchFocus _focus;

  @override
  void initState() {
    super.initState();
    // Avant le premier build : les requêtes qu'il lance passent déjà devant.
    _focus = ref.read(fetchFocusProvider)..site = widget.site;
    final secs = ref.read(settingsProvider).refreshSeconds;
    _ticker = RefreshTicker(Duration(seconds: secs), () {
      if (mounted) _refreshVisible();
    });
    // Rafraîchit en fond à l'ouverture si des données sont déjà en cache
    // (réouverture d'un site récent) : on affiche le cache tout de suite et on
    // met à jour derrière, sans repasser par le spinner.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final w = ref.read(windowProvider);
      if (w != null && ref.read(siteStatsProvider((widget.site, w))).hasValue) {
        _refreshVisible();
      }
    });
  }

  /// N'invalide que ce qui est à l'écran. Rafraîchir les familles entières
  /// relancerait toutes les dimensions et toutes les périodes visitées depuis
  /// l'ouverture de l'app.
  void _refreshVisible() {
    final w = refreshedWindow(ref);
    if (w == null) return;
    ref.invalidate(siteStatsProvider((widget.site, w)));
    ref.invalidate(siteCompareVisitorsProvider((widget.site, w)));
    ref.invalidate(siteLiveProvider(widget.site));
    ref.invalidate(siteLivePagesProvider(widget.site));
    if (_tab == _DetailTab.events) {
      ref.invalidate(eventsProvider((widget.site, w)));
      return;
    }
    if (_tab == _DetailTab.indicators) {
      for (final ind in ref.read(siteIndicatorsProvider(widget.site))) {
        ref.invalidate(indicatorDataProvider((widget.site, w, ind)));
      }
      return;
    }
    for (final dim in ref.read(metricSectionsProvider).values) {
      ref.invalidate(siteMetricProvider((widget.site, w, dim)));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    // Entre deux sites, le nouveau écran s'ouvre avant que l'ancien parte.
    if (_focus.site == widget.site) _focus.site = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.glance;
    final periodState = ref.watch(periodProvider);
    final window = ref.watch(windowProvider);

    final async = window == null
        ? const AsyncValue<SiteStats>.loading()
        : ref.watch(siteStatsProvider((widget.site, window)));
    if (async.hasValue) {
      _lastStats = async.value;
      _lastStatsWindow = window;
    }
    // Rechargement en fond de la même période → on garde l'affichage précédent.
    // Changement de période → on montre bien le chargement (données
    // différentes). Au démarrage à froid, on repart du cache disque.
    final stats = async.value ??
        (_lastStatsWindow == window ? _lastStats : null) ??
        (window == null
            ? null
            : ref.watch(cachedStatsProvider((widget.site, window))));
    final refreshing = async.isLoading && stats != null;
    final live = ref.watch(siteLiveProvider(widget.site)).value ?? 0;

    // Onglets affichés dès l'ouverture (pas de décalage) : on part de la
    // dernière réponse connue (persistée), sinon optimiste (affichés) tant que
    // le réseau n'a pas répondu. Un site confirmé sans événements les masque.
    final hasEvents = ref.watch(siteHasEventsProvider(widget.site)).value ??
        ref.watch(siteHasEventsCachedProvider(widget.site)) ??
        true;
    // Les tableaux se construisent sur des événements, et le fournisseur doit
    // savoir les calculer. Décidé sur le genre du compte, synchrone : pas
    // d'onglet qui apparaît après coup.
    final kind = ref.watch(accountsProvider.select(
      (all) => all
          .where((a) => a.id == widget.site.accountId)
          .map((a) => a.kind)
          .firstOrNull,
    ));
    // Une source de métriques ouvre l'onglet même sans événements : ses
    // indicateurs ne passent pas par le fournisseur d'analytics.
    final hasSource = ref.watch(siteHasMetricsSourceProvider(widget.site));
    final showIndicators = hasSource ||
        (hasEvents && kind != null && supportedIndicatorsFor(kind).isNotEmpty);
    // Onglet courant devenu indisponible (site sans événements, compte
    // changé) → retour à la vue d'ensemble.
    final tab = switch (_tab) {
      _DetailTab.events when hasEvents => _DetailTab.events,
      _DetailTab.indicators when showIndicators => _DetailTab.indicators,
      _ => _DetailTab.overview,
    };

    return Scaffold(
      body: Stack(
        children: [
          RefreshIndicator(
            color: p.accent,
            backgroundColor: p.surface,
            onRefresh: () async {
              _refreshVisible();
              if (window != null) {
                await ref.read(siteStatsProvider((widget.site, window)).future);
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.fromLTRB(
                0,
                MediaQuery.of(context).padding.top + 14,
                0,
                40,
              ),
              children: [
                // En-tête.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      if (!widget.embedded) ...[
                        GlanceIconButton(
                          icon: Icons.arrow_back_ios_new_rounded,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Text(
                          widget.site.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GT.display(26, color: p.fg),
                        ),
                      ),
                      const SizedBox(width: 10),
                      LivePill(count: live, text: '$live'),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                PeriodControls(onPickCustom: () => pickCustomPeriod(context, ref)),
                GlanceReveal(
                  show: periodState.canNavigateDays,
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: DayNav(),
                  ),
                ),
                GlanceReveal(
                  show: periodState.canNavigateWeeks,
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: WeekNav(),
                  ),
                ),
                GlanceReveal(
                  show: periodState.canNavigateMonths,
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: MonthNav(),
                  ),
                ),
                GlanceReveal(
                  show: periodState.canNavigateYears,
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
                    child: YearNav(),
                  ),
                ),
                const SizedBox(height: 18),

                // Onglets Vue d'ensemble / Événements (le 2e uniquement s'il y
                // a des événements) : la barre se déplie au lieu de pousser le
                // contenu.
                GlanceReveal(
                  show: hasEvents || showIndicators,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: _SegTabs(
                      current: tab,
                      showEvents: hasEvents,
                      showIndicators: showIndicators,
                      onChanged: (t) => setState(() => _tab = t),
                    ),
                  ),
                ),

                GlanceSwap(
                  child: KeyedSubtree(
                    // La fenêtre fait partie de la clé : l'onglet Événements
                    // garde sinon les courbes décochées d'une autre période,
                    // dont les noms peuvent ne plus exister.
                    key: ValueKey(tab != _DetailTab.overview
                        ? (tab, window)
                        : window == null || stats == null
                            ? (async.hasError ? 'error' : 'loading')
                            : 'stats'),
                    child: tab == _DetailTab.indicators
                        ? (window == null
                            ? const _Loading()
                            : IndicatorsTab(site: widget.site, window: window))
                        : tab == _DetailTab.events
                        ? (window == null
                            ? const _Loading()
                            : _EventsTab(site: widget.site, window: window))
                        : window == null || stats == null
                            ? (async.hasError
                                ? const _LoadError()
                                : const _Loading())
                            : _DetailBody(
                                stats: stats,
                                window: window,
                                site: widget.site,
                              ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top,
            left: 0,
            right: 0,
            child: RefreshBar(visible: refreshing),
          ),
        ],
      ),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({
    required this.stats,
    required this.window,
    required this.site,
  });
  final SiteStats stats;
  final DateWindow window;
  final Site site;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.glance;
    final s = stats.summary;
    final hidden = ref.watch(settingsProvider.select((s) => s.hiddenSeries));
    // Rogne le préfixe vide sur « Tout » : sans effet ailleurs. La prévision
    // (bucket courant) en bénéficie aussi — la moyenne n'est plus tirée vers le
    // bas par des années à zéro.
    final series = displaySeries(stats.series, window);
    final forecast = buildForecast(
      series: series,
      window: window,
      reference: stats.refSeries,
      daily: stats.daily,
    );
    final compare = ref.watch(periodProvider.select((p) => p.compare));
    final compareSeries = compare
        ? ref.watch(siteCompareSeriesProvider((site, window))).value
        : null;
    final soFar = deltaUsesPreviousSoFar(window,
        compare: compare,
        base: ref.watch(settingsProvider.select((s) => s.compareBase)));
    final compareVisitors = soFar
        ? ref.watch(siteCompareVisitorsProvider((site, window))).value
        : null;
    final delta = visitorsDelta(
        s.visitors, soFar ? compareVisitors : s.prevVisitors);
    final live = ref.watch(siteLiveProvider(site)).value ?? 0;
    final livePages =
        ref.watch(siteLivePagesProvider(site)).value ?? const <LivePage>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Grand chiffre + delta.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel(context.l10n.detailVisitorsUnique),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(fmtInt(s.visitors), style: GT.stat(54, color: p.fg)),
                  const SizedBox(width: 12),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DeltaText(delta, fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, c) => GlanceChart(
                series: series,
                unit: window.unit,
                height: chartHeightFor(c.maxWidth, base: 172),
                showPageviews: true,
                visitorsTotal: s.visitors,
                pageviewsTotal: s.pageviews,
                forecast: forecast,
                compareSeries: compareSeries,
                compareTotal: compareVisitors,
                compareLabel: compareLabelFor(context.l10n, window,
                    ref.watch(settingsProvider.select((s) => s.compareBase))),
                compareOn: compare,
                onToggleCompare: previousPeriodWindow(window) == null
                    ? null
                    : ref.read(periodProvider.notifier).toggleCompare,
                hidden: hidden,
                style: ref.watch(settingsProvider.select((s) => s.chartStyle)),
                onToggle: (k) =>
                    ref.read(settingsProvider.notifier).toggleSeries(k),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        // KPIs.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              _Kpi(label: context.l10n.detailKpiVisits, value: fmtInt(s.visits)),
              const SizedBox(width: 10),
              _Kpi(label: context.l10n.detailKpiAvgDuration, value: fmtDuration(s.avgVisit)),
              const SizedBox(width: 10),
              _Kpi(
                label: context.l10n.detailKpiBounce,
                value: fmtPct(s.bounceRatePct, decimals: 0),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        // En direct.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GlanceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    SectionLabel(context.l10n.detailLiveNow),
                    LivePill(count: live, text: '$live'),
                  ],
                ),
                const SizedBox(height: 6),
                if (livePages.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      context.l10n.detailLiveNobody,
                      style: GT.body(13, color: p.fg3),
                    ),
                  )
                else
                  for (final lp in livePages)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: p.line)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              lp.path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GT.mono(12, color: p.fg),
                            ),
                          ),
                          Text(
                            '${lp.count}',
                            style: GT.mono(12, weight: 600, color: p.fg2),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: MetricSectionGrid(
            site: site,
            window: window,
            visitors: s.visitors,
          ),
        ),
      ],
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 60),
        child: Center(
          child: CircularProgressIndicator(
            color: context.glance.accent,
            strokeWidth: 2.4,
          ),
        ),
      );
}

class _LoadError extends StatelessWidget {
  const _LoadError();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 40),
        child: Center(
          child: Text(
            context.l10n.homeLoadFailed,
            style: GT.body(15, color: context.glance.fg2),
          ),
        ),
      );
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.glance;
    return Expanded(
      child: GlanceCard(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionLabel(label),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: GT.stat(22, color: p.fg)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Segmenté à 2 ou 3 onglets (Vue d'ensemble / Événements / Tableaux).
class _SegTabs extends StatelessWidget {
  const _SegTabs({
    required this.current,
    required this.showEvents,
    required this.showIndicators,
    required this.onChanged,
  });
  final _DetailTab current;
  final bool showEvents;
  final bool showIndicators;
  final ValueChanged<_DetailTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.glance;
    Widget seg(_DetailTab tab, String label) {
      final on = tab == current;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(tab),
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: kMotionFast,
            curve: kCurveOut,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? p.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: on ? p.shadow : null,
            ),
            // À trois segments, « Vue d'ensemble » frôle les ~91 pt d'un
            // iPhone SE : 13 pt, et `scaleDown` plutôt qu'une coupure si
            // l'échelle de texte du système l'élargit encore.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: GT.body(showIndicators ? 13 : 14, weight: on ? 600 : 400,
                    color: on ? p.fg : p.fg2),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.chip,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          seg(_DetailTab.overview, context.l10n.detailTabOverview),
          if (showEvents) seg(_DetailTab.events, context.l10n.detailTabEvents),
          if (showIndicators) seg(_DetailTab.indicators, context.l10n.detailTabDashboards),
        ],
      ),
    );
  }
}

/// Contenu de l'onglet Événements : total + graphe + répartition par nom.
class _EventsTab extends ConsumerStatefulWidget {
  const _EventsTab({required this.site, required this.window});
  final Site site;
  final DateWindow window;

  @override
  ConsumerState<_EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends ConsumerState<_EventsTab> {
  // Événements masqués du graphique (décochés dans la légende).
  final Set<String> _hidden = {};
  // Au-delà de ce nombre, on masque par défaut les événements les moins
  // fréquents pour garder le graphe lisible (ils restent activables).
  static const _defaultVisible = 6;
  bool _defaultsApplied = false;

  @override
  Widget build(BuildContext context) {
    final p = context.glance;
    final async = ref.watch(eventsProvider((widget.site, widget.window)));
    final data = async.value;

    if (data == null) {
      return async.hasError ? const _LoadError() : const _Loading();
    }

    if (data.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 50),
        child: Column(
          children: [
            Icon(Icons.bolt_outlined, size: 34, color: p.fg3),
            const SizedBox(height: 12),
            Text(context.l10n.detailEventsEmpty,
                style: GT.body(15, color: p.fg2)),
          ],
        ),
      );
    }

    // Couleur stable par nom (ordre global trié par total).
    final colors = <String, Color>{
      for (var i = 0; i < data.series.length; i++)
        data.series[i].name: eventColorAt(i),
    };

    // Masquage par défaut au-delà de N événements (une seule fois).
    if (!_defaultsApplied && data.series.length > _defaultVisible) {
      _hidden.addAll(data.series.skip(_defaultVisible).map((e) => e.name));
    }
    _defaultsApplied = true;

    final visible =
        data.series.where((s) => !_hidden.contains(s.name)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel(context.l10n.detailEventsTriggered),
              const SizedBox(height: 8),
              Text(fmtInt(data.total), style: GT.stat(54, color: p.fg)),
              const SizedBox(height: 16),
              // Légende cliquable = filtre des courbes.
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in data.series)
                    EventChip(
                      label: s.name,
                      color: colors[s.name]!,
                      on: !_hidden.contains(s.name),
                      onTap: () => setState(() {
                        if (!_hidden.remove(s.name)) _hidden.add(s.name);
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, c) => EventsChart(
                  series: visible,
                  colors: colors,
                  unit: data.unit,
                  height: chartHeightFor(c.maxWidth, base: 200),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GlanceCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: SectionLabel(context.l10n.detailEventsByEvent),
                ),
                MetricBars(
                  rows: data.breakdown
                      .map((r) => MetricBarRow(
                            label: r.label,
                            value: r.value,
                            color: colors[r.label],
                          ))
                      .toList(),
                  mono: true,
                  total: data.total,
                  accountId: widget.site.accountId,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
