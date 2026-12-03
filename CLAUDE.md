# CLAUDE.md — `glance`

**Glance** — client mobile d'analytics multi-outils (« Vos statistiques, en un clin d'œil »). Un client simple et lisible par-dessus **Umami**, **Plausible** (et bientôt Fathom). Maquette Claude Design « Glance - Analytics mobile », Direction A (crème + vert forêt).

## Stack

- **Flutter** (iOS + Android), Dart 3, `useMaterial3`
- **flutter_riverpod 3** (état + injection), **dio** (HTTP), **fl_chart** (graphiques), **flutter_secure_storage** (identifiants → Keychain), **shared_preferences** (comptes + réglages), **intl** (dates/nombres fr_FR), **flutter_timezone** (bucketing horaire correct)
- Fonts variables bundlées : **Fredoka** (titres/chiffres), **Geist** (corps), **JetBrains Mono** (labels/mono). Poids pilotés par `FontVariation('wght', …)` — voir `lib/theme/type.dart`.

## Architecture (couches)

```
lib/
  core/        format, countries (nom+drapeau), entities (navigateurs/appareils/canaux/langues en FR),
               metric_icon (URL + clé de cache d'une icône), errors, pool (limiteur de concurrence)
  data/
    models/    Site, StatsSummary, SeriesPoint, MetricRow, LivePage, DataRange, Account, Period,
               dimension (MetricType + MetricSection)
    providers/ AnalyticsProvider (interface) + UmamiProvider, PlausibleProvider, FathomProvider (stub) + factory
    repository/AccountsRepository (comptes en prefs, creds en secure storage)
  state/       providers Riverpod (accounts, sites, home, métriques, icônes), period_state (+ windowProvider),
               settings, home_data, metric_sections, indicators (tableaux)
  theme/       palette (ThemeExtension light+dark), type, theme, motion (tokens durées/curves)
  ui/          onboarding-vide (home), home, detail (+ metric_sections), dashboards (+ editor),
               direct, add (+ site_picker), settings, widgets/
  dev/         seed.dart (amorçage --dart-define, inerte sans defines)
```

**Règle d'or** : la couche UI ne parle qu'à l'interface `AnalyticsProvider`. Ajouter un fournisseur = une classe qui l'implémente + une entrée dans `buildProvider` + les `credentialFieldsFor` (+ `supportedIndicatorsFor` s'il sait calculer des tableaux). Rien d'autre à toucher.

## Traduction (i18n)

Français (langue source) et anglais ; l'allemand, l'espagnol, le portugais (Brésil) et le chinois simplifié suivent (ticket n° 16).
- **Où** : `lib/l10n/app_fr.arb` = **gabarit**, `app_en.arb`, `l10n.yaml`. Les fichiers générés (`app_localizations*.dart`) sont **commités** : `flutter gen-l10n` après chaque modification d'un ARB. Accès : `context.l10n.maClé` (`lib/l10n/l10n.dart`).
- **Ajouter une langue en 3 étapes** : (1) écrire `lib/l10n/app_<code>.arb` (`app_pt_BR.arb`, `app_zh_Hans.arb`) avec **toutes** les clés du gabarit ; (2) ajouter l'étiquette (`pt-BR`, `zh-Hans`) à `LOCALES` de `tool/gen_display_names.mjs` et relancer `node tool/gen_display_names.mjs` (pays et langues) ; (3) ajouter la langue à `CFBundleLocalizations` (ios/macos `Info.plist`, widgets compris), `Localizable.xcstrings` (`ios/GlanceWidget`) et `android/app/src/main/res/values-<code>/strings.xml`. Le sélecteur « Langue » (Réglages) se construit sur `AppLocalizations.supportedLocales` : rien d'autre à toucher.
- **Langue** : celle du système, sinon **anglais** (`resolveGlanceLocale`) ; réglage « Langue » persisté dans `state/settings` (`null` = automatique). Un délégué pose `Intl.defaultLocale` : `core/format.dart` et tous les `DateFormat`/`NumberFormat` s'écrivent **sans locale** (jamais `'fr_FR'`).
- **Règle** : pas de texte en dur, **pas de concaténation** de morceaux traduits (l'ordre des mots change) : une phrase = une clé à placeholders, pluriels en ICU (`{count, plural, =1{…} other{…}}`). Clés camelCase préfixées par l'écran, `@description` si le contexte n'est pas évident.
- **Hors widgets** : pas de `BuildContext` dans la logique. Les erreurs sont des `LocalizedError` (`core/errors.dart`, `message(l10n)`) ; les messages d'état sont des enums (`SyncMessage`) que l'UI traduit ; les fonctions pures de libellés (`Period.label(l10n)`, `deviceName(l10n, …)`) reçoivent un `AppLocalizations`.
- **Pays et langues** : `lib/l10n/display_names.dart` est **généré** (CLDR via `Intl.DisplayNames` de Node), ne pas l'éditer. Navigateurs et OS sont des noms propres.
- **Widgets natifs** : iOS/macOS `ios/GlanceWidget/Localizable.xcstrings` (clés = texte français, suit la langue de l'app grâce à la clé `locale` publiée par Flutter) ; Android `values/` (anglais) + `values-fr/` (suit la langue du système). Le libellé de période et `locale` sont publiés par `WidgetPublisher`.
- **Tests** : rendent en français (`test/helpers/l10n.dart` : `locale: testLocale` + `glanceLocalizationsDelegates`). `test/i18n_test.dart` couvre l'anglais, le pluriel, les dates et le repli.
- Lien « Comment ça marche ? » : `metricsDocUrl(Locale)` → page FR en français, page EN ailleurs.

## Flux produit

1. **Accueil vide brandé** (aucun compte) → « Ajouter une source ».
2. **Ajout en 2 étapes** : fournisseur + identifiants → `listSites()` → **écran de choix des sites** (`site_picker`) : *tous les sites* (suit aussi les futurs) **ou** sélection explicite.
3. Plusieurs comptes/fournisseurs coexistent. Home = union des sites sélectionnés de chaque compte.
4. Détail par site : périodes (`today/24h/semaine/7j/30j/mois/12m/annee/perso`), graphe, KPIs, live, top pages/sources/pays. `semaine` (« Cette semaine »), `mois` (« Ce mois-ci ») et `annee` (« Cette année ») sont calendaires : du premier jour de la semaine / 1er du mois / 1er janvier à maintenant.

La sélection de sites est éditable après coup : Réglages → tap sur le compte → « Choisir les sites ».

**Nouveaux sites** : l'écran de choix sépare les sites cochés aujourd'hui de la case
« Afficher les nouveaux sites ». Cochée, la sélection s'enregistre comme une
**exclusion** (`Account.sites == null` + `excludedSites`) : un site créé plus tard n'y
figure pas, il s'affiche donc seul. Décochée, c'est une liste explicite (`sites`).
- ⚠️ L'ancien écran passait en liste explicite dès qu'on touchait un site, et ce suivi
  se perdait en silence (vécu : 87 sites sur 87 en liste, le 88ᵉ invisible). Une liste
  qui couvre tous les sites se rouvre donc avec la case cochée.
- `excludedSites` est une clé JSON **facultative** : une app plus ancienne l'ignore et
  affiche tout, ce qui est le repli sans danger (même raison que `indicators` en synchro).
- La liste des sites (`sitesProvider`, `accountSitesProvider`) est en cache depuis le
  lancement : tirer pour rafraîchir l'accueil la recharge, et l'écran de choix la
  recharge à l'ouverture. La minuterie, elle, n'y touche pas (une liste par compte à
  chaque tick).

**Recherche de sites** : un champ au-dessus des cartes de l'accueil, de la barre
latérale du bureau et de l'écran de choix, dès que la liste dépasse
`kSiteSearchThreshold` (6) sites. Il cherche dans le nom **et** le domaine, sans tenir compte de la casse ni des
accents, et chaque mot doit y figurer (`core/site_search.dart`, testé).
- Elle ne filtre **que les cartes** : le total et la courbe restent ceux du groupe.
- Le champ reste affiché tant qu'une requête est active, même sous le seuil.
  Sinon, passer à un petit groupe laisserait un filtre invisible.
- Dans l'écran de choix, « Tout cocher / décocher » ne porte que sur les sites
  affichés : on coche d'un geste tous les sites d'un même client.

## Chargement des données (incrémental)

**Un provider par site**, pas un gros lot. Chaque carte s'affiche/s'actualise dès que SA donnée arrive :
- `siteStatsProvider((site, window))` (autoDispose) : résumé + série d'un site.
- `siteLiveProvider(site)` (autoDispose) : visiteurs en direct (indépendant de la période).
- `homeTotalsProvider(window)` : `Provider` qui `watch` tous les providers par site et recompose les totaux **au fil de l'eau** (le total monte pendant le chargement).
- La concurrence est plafonnée par un **sémaphore** partagé (`fetchGateProvider`, 6) — sinon N sites = 3N requêtes simultanées.
- Les cartes non chargées montrent un **squelette** (`_GridSkeleton`/`_TileSkeleton`) ; une carte en échec devient `_SiteErrorCard` sans bloquer les autres.
- Accueil : cartes **triées par visiteurs** (chargés en tête, squelettes à la suite) ; `ValueKey(site)` sur chaque slot → Flutter déplace au lieu de reconstruire. Direct trie par live.
- Auto-refresh / pull : `ref.invalidate(siteStatsProvider)` + `ref.invalidate(siteLiveProvider)` (familles entières) → refetch en place, valeurs précédentes conservées (pas de flash). Une fine `RefreshBar` en haut tant que `homeTotals.loading`.

## Les données d'un site : quatre sections, façon Umami

Le détail d'un site montre **Pages** (Chemins / Entrée / Sortie / Titre),
**Sources** (Référents / Canaux / Requêtes), **Environnement** (Navigateurs / OS /
Appareils / Écrans) et **Emplacement** (Pays / Régions / Villes / Langues) — le
découpage et les libellés d'Umami, pour qu'on retrouve son vocabulaire.

- `data/models/dimension.dart` : `MetricType` (16 dimensions) + `MetricSection`
  (leur regroupement) + la famille d'icône de chacune. `MetricType.key` est la clé
  d'API Umami **et** la clé de persistance — ne jamais la dériver de `name`.
- Un provider par dimension : `siteMetricProvider((site, window, type))`, en
  `cacheFor` (pas `cacheSession` : 16 dimensions × 9 périodes retiendraient tout ce
  qui a été feuilleté). Changer de sous-dimension ne recharge que celle-là.
- La sous-dimension choisie est persistée par section (`metricSectionsProvider`),
  pas par site : c'est une habitude de lecture.
- **Le rafraîchissement n'invalide que les 4 clés affichées** — `ref.invalidate` sur
  la famille entière relancerait des dizaines de requêtes par tick.
- Grille : `MetricSectionGrid` répartit en colonnes-seaux (`LayoutBuilder` +
  `Row` de `Column`), selon `constraints.maxWidth` — **jamais**
  `MediaQuery.size` : le panneau central du bureau est plus étroit que la fenêtre,
  et franchir `kDesktopBreakpoint` fait apparaître 320 px de barre latérale, donc
  *élargir* la fenêtre peut *réduire* la place. Une `GridView` imposerait à chaque
  rangée la hauteur de sa plus haute carte ; ici `MetricBars.reserveRows` garde
  toutes les cartes à la même hauteur.
- **1, 2 ou 4 colonnes, jamais 3** (`MetricSectionGrid.columnsFor`, testé) : à
  trois, la 4ᵉ section restait seule sous la première. Les quatre tiennent sur
  une ligne dès ~1200 px, donc sur un grand écran : le panneau central du bureau
  va jusqu'à **1800 px** (`_centerMaxWidth`, réglages à 900). Les grands
  graphiques (détail, événements, aperçu du bureau) prennent un cinquième de leur
  largeur en hauteur, entre leur hauteur de téléphone et 360 px
  (`chartHeightFor`).
- **Pourcentage = part de `summary.visitors`**, jamais la somme des lignes reçues
  (qui dépend du nombre de lignes demandées : en afficher une de plus changerait
  tous les pourcentages). Vérifié sur l'instance : toutes les dimensions Umami
  comptent des visiteurs uniques (`max(y) ≤ visitors` sur 3 sites × 9 dimensions).
  Les dimensions multivaluées (chemins, titres) dépassent 100 % cumulés — c'est
  correct (« part des visiteurs qui ont vu cette page »), et chaque ligne est
  bornée à 100 %.

## Icônes des lignes de données

`core/metric_icon.dart` (pur, testé) dit d'où vient l'icône ; `FaviconCache.fromUrl`
la télécharge et la garde sur disque ; `iconProvider` la sert, derrière un
**sémaphore dédié** (`iconGateProvider`, 4) — une carte peut en demander 40 d'un
coup, elles ne doivent pas concurrencer les requêtes de statistiques.

- **Référents** → `icons.duckduckgo.com/ip3/<domaine>.ico`, comme Umami. Le domaine
  passe par `normDomain` (sans `www.`, sans port) : sinon 404, et un échec est
  mémorisé 7 jours.
- **Navigateurs / OS** → `<instance>/images/{browser,os}/<slug>.png`, servis
  publiquement par Umami. ⚠️ Le slug vient du **code brut**, jamais du libellé
  français : `browserName('crios')` vaut « Chrome (iOS) », dont le slug n'existe pas.
  La clé de cache porte l'hôte de l'instance — deux comptes peuvent servir des
  images différentes sous le même nom.
- **Appareils / pays** → dessinés localement (glyphe Material, drapeau émoji).
- ⚠️ Le slug remplace **tout** caractère non alphanumérique par un tiret, pas
  seulement les espaces : « Windows 8.1 » donne `windows-8-1.png`. Et seule une
  réponse du serveur vaut « pas d'icône » — une coupure réseau ne doit pas
  inscrire une absence pour sept jours.
- Flutter décode nativement les `.ico`, y compris les vrais ICO 32 bits non-PNG
  (vérifié sur google.com et github.com) : aucun décodeur à embarquer.

## Période partagée (synchro entre écrans)

`periodProvider` (`state/period_state.dart`) porte la période **et la granularité**
sélectionnées pour toute l'app. La fenêtre est **alignée sur la grille** (cf.
`Period.window` : borne de fin plafonnée à l'unité suivante) donc elle est **stable**
entre deux builds d'une même heure/jour → la clé des `family` ne change pas, pas de
reload en boucle.

⚠️ **Tous les écrans et toutes les minuteries lisent `windowProvider`**, jamais
`PeriodState.resolve()` (volontairement renommé pour que le compilateur signale les
oublis). Trois exceptions commentées : `siteHasEventsProvider` (30 j fixes,
indépendants de la période), le test de connexion d'`add_source_screen`, et les
suggestions de l'éditeur de tableaux (`state/indicators.dart`, 30 j fixes). Un écran
qui résoudrait la fenêtre lui-même ferait fetcher une seconde grappe complète, et
son `invalidate` viserait une clé que plus personne n'écoute — le graphe cesserait
de se rafraîchir **sans aucune erreur**.

`windowProvider` rend `null` tant que « Tout » attend sa date de première donnée :
l'appelant montre son squelette sans rien déclencher.

⚠️ **`windowProvider` ne lit l'heure qu'à son calcul**, et ne se recalcule que
quand la période change. Les minuteries et le « tirer pour rafraîchir » passent
donc par `refreshedWindow` / `refreshVisibleStats` (`state/refresh.dart`), qui
l'invalident avant de le relire : une fenêtre identique ne notifie personne.
Vécu : app restée ouverte, « Aujourd'hui » rechargeait la fenêtre de la veille
(et le delta contre la veille d'avant) jusqu'à ce qu'on change de période. Les
minuteries d'écran sont des `RefreshTicker` (`ui/widgets/refresh_ticker.dart`),
qui rafraîchissent aussi au retour au premier plan : une `Timer.periodic` ne
tourne pas en arrière-plan.

### La barre de contrôles

`PeriodControls` (`ui/widgets/period_controls.dart`), sous le titre de chaque
écran : les périodes sur toute la largeur, puis un bouton **« Affichage »** qui
ouvre un **menu déroulant** (`MenuAnchor`) — découpage, courbe ou barres — et,
sur l'accueil, la bascule liste/grille à droite.

Les réglages tenaient auparavant dans des boutons sans libellé posés **à droite
des périodes**, qu'ils recouvraient, et les premières périodes n'étaient plus
atteignables sans faire défiler. Dans le menu, chaque réglage porte son nom. Une
feuille du bas a précédé le menu : disproportionnée pour deux réglages.
- Le menu **reste ouvert** quand on change un réglage (on règle les deux d'affilée,
  le graphique change derrière) ; un tap à l'extérieur le ferme.
- Bouton à droite (une ligne) → le menu s'aligne sur **sa droite** : `MenuAnchor`
  s'ancre à gauche, d'où un `alignmentOffset` calculé par `_DisplayPanel.widthOf`.
  Bouton à gauche (téléphone, deux lignes) → aligné à gauche.
- Des `Row` dans le menu, pas `ChipRow` ni `Wrap` : un menu prend sa largeur
  intrinsèque, qu'une zone défilante n'a pas, et un `Wrap` calé sur une largeur
  calculée passait la dernière puce à la ligne pour un pixel d'arrondi.

**Une ligne ou deux, selon la place.** Un `LayoutBuilder` (jamais `MediaQuery.size`)
mesure les périodes sur leur contenu réel (`GlanceChip.widthOf`, `TextPainter`) et
y ajoute le bouton et la bascule : si le tout tient sans défilement, tout est sur
**une seule ligne** (périodes à gauche en `Expanded`, bouton et bascule à droite) ;
sinon les contrôles passent sur la seconde ligne (téléphone). Trois paliers, dans
l'ordre : bouton avec son libellé ; bouton **réduit à l'icône**, avec « Affichage »
dans l'infobulle (le panneau central du bureau, vers 860 px, rate le libellé de
quelques pixels) ; deux lignes. Les tests rendent en Ahem (glyphes carrés) : les
périodes y font ~980 px au lieu de ~450, d'où une « grande » largeur de test plus
grande qu'un vrai bureau.

### La comparaison vit dans la légende

« Période précédente » est un élément de la légende du grand graphique (accueil,
détail, bureau), **décoché par défaut**, à côté des courbes qu'il compare : un
interrupteur rangé dans une feuille ne disait pas ce qu'il allait ajouter au
graphique, et son état obligeait à une annonce sur le bouton « Affichage ».

⚠️ **Une seule source de vérité : `PeriodState.compare`** (non persisté, faux au
lancement). C'est lui qui déclenche le chargement de la période précédente
(`siteCompareSeriesProvider`) ; la clé `compare` n'existe plus dans
`settings.hiddenSeries`, sans quoi deux états « visible » pourraient diverger.
`GlanceChart` reçoit `compareOn` + `onToggleCompare`, et cet élément disparaît
quand `previousPeriodWindow(window) == null` (« Tout », période personnalisée trop
large) : `onToggleCompare` vaut alors `null`.

**Une journée se compare à la veille ou à 7 jours avant** (`CompareBase`, réglage
persisté `glance.compare.base`, veille par défaut) : le même jour de la semaine
d'avant, parce qu'un lundi ne ressemble pas à un dimanche. Section « Comparer à » du
menu « Affichage », visible seulement quand `compareBaseApplies(window)` (journée en
cours **ou** passée) ; ailleurs la comparaison reste la période d'avant.
- Choisir une journée **coche aussi la comparaison** : sinon le choix ne changerait
  rien de visible et passerait pour inopérant.
- `siteCompareSeriesProvider` n'écoute le réglage que sur une journée : le changer
  ne relance que la série comparée.
- La légende et l'infobulle disent « 7 jours avant » au lieu de « Période
  précédente » (`compareLabelFor` → `GlanceChart.compareLabel`).
- **Le delta des visiteurs suit la même référence que la légende**
  (`deltaUsesPreviousSoFar`) : comparaison cochée, semaine / mois / année, ou
  journée face à 7 jours avant → le chiffre de « Période précédente »
  (`siteCompareVisitorsProvider`, une requête par site) ; sinon (glissantes, journée
  face à la veille) le `comparison` d'Umami, gratuit. Umami compare à la même
  **durée** juste avant : un mardi, « cette semaine » face au week-end ; le 24,
  « ce mois-ci » face aux 24 derniers jours d'octobre. Vécu : « ▼ 25,6 % » (contre hier) à côté de
  « 183 · 7 jours avant » pour 201 visiteurs. Pendant que la référence charge, pas
  de delta (`SiteCard.deltaBase` null, **sans repli** sur `summary.prevVisitors`),
  et le total ne compare que les cartes qui ont la leur (`comparedVisitors`). Les
  widgets natifs publient le même delta que l'app.

**Le chiffre de « Période précédente »** dans la légende = visiteurs uniques de la
période comparée **arrêtée au même point d'avancement** (`previousPeriodSoFar`) : à
14 h 30, hier (ou 7 jours avant) de 0 h à 14 h 30 ; le 24, le mois dernier du 1er au
24. Décalage calendaire, pas une durée (un changement d'heure décalerait d'une
heure), borné à la fin de la période d'avant. Une fenêtre terminée se compare à la
période d'avant entière. Une requête `/stats` par site (`siteCompareVisitorsProvider`),
seulement comparaison cochée, **invalidée avec `siteStatsProvider`** à chaque tick :
le chiffre avance avec l'heure. Plausible ne prend que des dates : il compte la
journée entière.

⚠️ **`/stats` s'arrête à maintenant, pas à `w.end`** (`UmamiProvider.summary`). La
fenêtre finit à la fin de l'heure en cours (clé stable), et Umami calcule
`comparison` sur la même durée juste avant : à 14 h 30, il comparait 14 h 30
d'aujourd'hui à 15 h d'hier, un delta biaisé vers le bas (jusqu'à une heure de
trafic en trop dans la référence). Seule la requête est bornée, jamais la fenêtre.

### Découpage du graphique (heure / jour / mois)

Dans le menu « Affichage », le découpage n'offre que
`allowedUnits(window)` — la règle d'Umami (`getMinimumUnit` : heure jusqu'à 30 j,
jour jusqu'à 7 mois, mois au-delà), bornée à **800 buckets** et à au moins 3 (pour
ne pas proposer « Mois » sur sept jours, qui donnerait une seule barre). Rien à
choisir sur « Aujourd'hui » → la section disparaît du menu.

⚠️ La granularité est appliquée **avant** le calcul des bornes (`Period.window(unit:)`),
jamais posée après coup dans le 3ᵉ champ de `DateWindow` : une journée demandée en
granularité jour donnerait alors une fenêtre plus courte qu'un bucket, donc une
**série vide et un graphe blanc, sans erreur**.

⚠️ Pas de `TimeUnit.year` : Umami la ramène de toute façon à `month`, et recoller
les 12 mois côté client surcompterait les visiteurs uniques.

### « Tout » part des vraies données

`/api/websites/:id/daterange` donne la première (et la dernière) mesure d'un site.
`siteDataStartProvider` la résout et la persiste ; `allTimeStartProvider` en prend
le minimum sur les sites affichés, **tout-ou-rien** (une borne qui reculerait à
chaque réponse relancerait une vague de requêtes par site).

⚠️ **Seul le début vient de l'API.** `endDate` bouge à chaque visite enregistrée :
l'utiliser ferait changer la clé des providers à chaque build — le bug
« chargement infini » documenté plus bas, en pire (`cacheSession` ne libère rien).
La fin reste `_ceil(now, unit)`, comme pour toutes les autres périodes.

⚠️ La fenêtre de « Tout » est **commune à tous les sites** de l'accueil :
`HomeData.fromCards` additionne les séries **par index de bucket**, donc des
fenêtres par site y additionneraient 2019 avec 2024. Corollaire assumé : changer
de groupe pendant que « Tout » est actif peut déplacer la borne commune, donc
tout recharger. C'est le prix d'un total juste.

### « Cette semaine »

Semaine civile, du **lundi** par défaut ; Réglages → « Début de semaine » propose le
dimanche (`WeekStart`, clé `glance.week.start`). `windowProvider` passe ce réglage à
`Period.window(firstWeekday:)`, et ne l'écoute que sur cette période. Navigation
semaine par semaine (`weekOffset`, `WeekNav` : « Semaine du 9 nov. »).
- ⚠️ La fenêtre porte **`DateWindow.week`** (comme `allTime`) : un lundi en heures,
  elle a la forme d'« aujourd'hui » ; un 1er du mois, celle de « ce mois-ci » ; une
  semaine en cours celle d'une période personnalisée. `calendarScopeOf` la lit en
  premier (`CalendarScope.week`). Le dimanche, elle a les bornes de « 7 jours » mais
  pas la même clé.
- Prévision jusqu'à la fin de la semaine, comparaison à la semaine d'avant (bucket
  à bucket : lundi face à lundi), « au même avancement » = 7 jours plus tôt.
- Cache disque : une clé par début de semaine (`semaine@day`, `semaine-dim@day`).

### La portée d'une fenêtre ne se devine pas de son début seul

`calendarScopeOf` (core/predict.dart) dit ce qu'une fenêtre recouvre — jour,
mois, année, ou rien de calendaire — et la prévision comme la comparaison s'y
adossent. Il lui faut les **trois** informations :
- le début seul confond, le 1er du mois, « aujourd'hui » et « ce mois-ci » ;
- la granularité seule confond « ce mois-ci » en heures avec « aujourd'hui » ;
- c'est la **fin** qui tranche : une journée ne dure pas plus de 24 h.

Reste un cas que rien ne départage : le 1er du mois, « aujourd'hui » et « ce
mois-ci en heures » donnent la même fenêtre. On retient la portée la plus
étroite — un horizon sous-estimé se lit, un horizon surestimé donne un chiffre
aberrant (mesuré avant correction : une prévision à ×65 sur l'écran du jour).

## Graphiques (point clé de la demande)

- `ui/widgets/chart_model.dart` : `ChartModel` décide une fois pour toutes des séries visibles, de l'échelle, de l'axe des temps — la courbe et les barres partagent exactement les mêmes décisions. Le réglage « Courbe / Barres » (Réglages → Apparence) choisit le moteur. En barres, la comparaison passe **derrière** la barre courante (`backDrawRodData`) et la prévision devient un remplissage bordé de pointillés (une barre ne se trace pas en trait discontinu) ; sous 2 px de large, le rendu **revient à la courbe**. `EventsChart` reste en lignes : 8 séries groupées y donneraient des barres d'un pixel.
- **Deux axes quand les deux courbes sont visibles** : visiteurs à gauche, pages vues à droite (`ChartModel.rightMaxY`, `chartNiceMax` propre à chaque série). Les pages vues font souvent plusieurs fois les visiteurs et, sur un axe commun, écrasaient la courbe verte. fl_chart n'a qu'un axe Y : les pages vues sont tracées à `v × maxY / rightMaxY` (`toPlot`), mais les **tooltips lisent toujours les valeurs réelles**. Une seule des deux visible → un seul axe à gauche, sans gouttière à droite. `chartNiceMax` donne des entiers multiples de 4 dès 1 (quatre graduations aux libellés distincts) par paliers 1 · 1,2 · 1,6 · 2 · 2,4 · 3,2 · 4 · 4,8 · 6 · 8.
- `ui/widgets/glance_chart.dart` (fl_chart) : courbe **lissée** (`isCurved`, `curveSmoothness`, cap/join round), **aire dégradée**, **échelle Y arrondie**, labels X selon la granularité, tooltip tactile. Deux courbes — **Visiteurs** (vert, aire) + **Pages vues** (gris) — avec légende cliquable (masquer/afficher) sur home/détail. (Les *visites* ne sont volontairement PAS tracées : par heure elles sont égales aux visiteurs — cf. gotcha `sessions ≠ visites` — donc redondantes ; elles restent en carte KPI du détail.) Remplace la barre de la maquette. Sparkline compacte des cartes = `ui/widgets/sparkline.dart`.
- `ui/widgets/events_chart.dart` : **multi-lignes, une couleur par événement** (palette `kEventPalette`), échelle Y partagée, tooltip listant chaque événement. Onglet Événements du détail : légende = puces cliquables (cocher/décocher les courbes ; au-delà de 6 events les moins fréquents sont masqués par défaut), barres de répartition colorées assorties.
- Helpers partagés dans `ui/widgets/chart_util.dart` (`chartNiceMax`, `chartTooltipDate`).

### Prévision (pointillé orange)

Les gros graphes (home/détail/desktop) prolongent la courbe visiteurs d'une **prévision en pointillé orange** (`palette.forecast`) quand la fenêtre contient du futur. Moteur pur dans `core/predict.dart` (testé dans `test/predict_test.dart`) :
- **En jours et en mois : projection jour par jour** (`core/daily_forecast.dart`, testé dans `test/daily_forecast_test.dart`). `siteStatsProvider` récupère en plus 63 jours de visiteurs par jour (`forecastHistoryWindow`, best-effort, porté par `SiteStats.daily` / `HomeData.totalDaily`). Chaque jour restant = **niveau des 7 derniers jours** (désaisonnalisé) × **profil de la semaine** sur 8 semaines, puis regroupé dans les buckets de la fenêtre. Un bucket mensuel compte des visiteurs *uniques* : la somme des jours est convertie au taux uniques/somme-des-jours observé (mois précédent complet, sinon mois en cours).
  - Choisi sur **banc d'essai** (2026-10-09, 96 mois réels de 10 sites Umami, coupures du 3 au 25) — erreur médiane sur le total du mois : **9,7 %**, contre 10,7 % Holt-Winters amorti (sa tendance n'apporte rien : 7 jours de niveau suivent déjà la croissance), 11,6 % rythme du mois seul, 16,1 % profil du mois précédent (l'ancienne méthode de « ce mois-ci »). Rejouer un banc d'essai avant de changer de modèle.
  - ⚠️ Ne jamais projeter à la **moyenne de la fenêtre** : sur « 12 m » / « cette année », elle inclut les mois d'avant le lancement (vécu : 1 565 annoncés pour un mois parti pour ~4 000).
- **En heures (et en repli si l'historique manque ou fait < 14 jours)** : « observé + rythme attendu × temps restant ». Pour « aujourd'hui », le rythme attendu = profil d'**hier** rescalé par le ratio observé/référence (`forecastReferenceWindow`, seule fenêtre de référence encore récupérée, `SiteStats.refSeries`). Sans profil, le bucket courant se complète à son propre rythme adossé au dernier bucket complet, et les buckets futurs le reprennent.
- La détection se fait **sur la fenêtre, pas sur la `Period`** (`forecastSpecFor`) : deux périodes qui résolvent la même fenêtre (ex. 12 m en décembre ≡ cette année) affichent la même prévision.
- Le total projeté de la légende = `total visiteurs uniques × growth` (ne PAS sommer les buckets projetés : un visiteur peut apparaître dans plusieurs buckets).
- Légende « Prévision » basculable, clé `forecast` dans `settings.hiddenSeries` (comme visiteurs/pages vues).

## Navigation interne (« Entre vos sites »)

Reprise mobile de la vue « referrals » du dashboard monkey : les referrers de chaque site sont croisés avec les domaines de TOUS les sites suivis (`core/internal_traffic.dart`, testé) → visiteurs que vos sites s'envoient entre eux. `state/internal_traffic.dart` : `siteReferrersProvider` (metric sources limit 50, cache session) + `internalTrafficProvider` (composition au fil de l'eau, pattern homeTotals). UI : carte compacte sur l'accueil (masquée si zéro flux) → écran `ui/network/internal_screen.dart` (KPI, qui envoie/reçoit, flux) ; badge « INTERNE » sur les sources du détail (self exclu). **Fenêtre courante seulement** — pas de séries journalières (N×30 appels, trop pour mobile).

## Tableaux (indicateurs construits sur les événements)

3ᵉ onglet du détail d'un site, à côté de « Vue d'ensemble » et « Événements ».
L'utilisateur y compose ses propres indicateurs à partir des événements du site.
Il en existe cinq types construits sur l'instance (`data/models/indicator.dart`),
plus la « Métrique du site » (cf. « Source de métriques ») :
- **Compteur** : un événement filtré.
- **Taux** : deux compteurs divisés.
- **Entonnoir** : 2 à 8 étapes.
- **Répartition** : les valeurs d'une propriété.
- **Sites** : les visiteurs uniques de plusieurs sites côte à côte (cf. plus bas).

Côté code :
- **Données** : `state/indicators.dart`.
- **Interface** : `ui/dashboards/`, et l'éditeur libre dans `ui/dashboards/editor/`.
- **Logique pure, testée** : `IndicatorDraft` (validation, nom proposé) et `core/indicator_math.dart` (ratio).

L'onglet s'affiche si le site a des événements **et** si
`supportedIndicatorsFor(kind)` n'est pas vide, **ou** si le site a une source de
métriques (cf. plus bas). Cette fonction est synchrone, à
côté de `credentialFieldsFor` : la visibilité se décide au premier build, sans
attendre d'instance. Couverture par fournisseur :
- **Umami** : les 5 types.
- **Plausible** : compteur, taux et répartition (sa Stats API n'a pas d'entonnoir,
  et le filtre de référent des « Sites » n'est implémenté que pour Umami).
- **Fathom** : aucun.

- ⚠️ **Tout passe par `/events/series`, jamais `/stats?event=`** : `/stats` ne
  compte que les pages vues et rend **0** pour un événement.
- **Filtres par propriété** : paramètres `epf0`, `epf1`… (combinés en ET), de la
  forme `<type>.<op>.<nom encodé>.<valeur>`. Le type est obligatoire : 1 texte,
  2 nombre, 3 booléen (ex. `epf0=1.eq.issue.complet`, `epf0=2.gte.reussite.80`).
  C'est pour ça qu'un `EventFilter` stocke le type de sa propriété. Le nom est
  encodé et ses `.` échappés (`umamiEventFilterParams`, testé).
- ⚠️ **`window` d'un entonnoir = des MINUTES entre deux étapes**, pas des jours
  comme le dit la doc d'Umami : son SQL fait `interval <window> minute`. Le défaut
  est 60, comme le formulaire d'Umami. Mesuré sur geography : 52 % de parties
  complètes avec 1 minute, 71,6 % avec 60. Les filtres d'étape n'acceptent que
  `eq neq c dnc`, pas de comparaison numérique. L'entonnoir relie les étapes **par
  session**, pas par partie.
- **Taux global = somme(A) / somme(B)**, jamais la moyenne des taux par bucket.
  Un bucket au dénominateur nul compte pour **0 %** par défaut : les trous
  déroutaient. L'option `gapsWhenEmpty` (case « Laisser un trou quand rien ne
  s'est passé », clé JSON `gaps`) les rend : rien ne s'est passé, ce n'est pas un
  échec mesuré, et un 0 % l'affirmerait. `ratioOf` reste pur et prend le choix en
  paramètre ; le taux global n'en dépend pas.
- **Répartition** : % = part du **total des événements** de la répartition.
  C'est l'inverse de la règle du détail (part de `summary.visitors`) : ici les
  lignes partitionnent un même événement, leur somme est donc le bon dénominateur.
- **Répartition « Évolution dans le temps »** (clé JSON facultative `overTime`) :
  une courbe par valeur (les `kBreakdownRows` = 8 premières) au-dessus des barres,
  et la carte prend **toute la largeur** de la grille. Une requête
  `/events/series` filtrée (`epf` `eq`) par valeur, plus une pour le type de la
  propriété : 10 requêtes au lieu d'une, d'où l'option plutôt qu'un défaut.
- **Grille** (`ui/dashboards/dashboard_grid.dart`, moteur pur et testé dans
  `core/grid_layout.dart`) : chaque carte a une place `x, y, w, h` en cellules,
  rangées de 40 px. Deux colonnes par « carte de 270 px » qui tient dans la
  largeur : 2 sur téléphone, 4, 6 sur le panneau central du bureau. Une carte
  jamais placée prend deux colonnes, comme avant la grille (une répartition dans
  le temps : toute la largeur).
  - **« Organiser »** (au-dessus des cartes) : la grille se dessine. Un appui long
    (220 ms) sur une carte la déplace, sa poignée ⠿ la déplace tout de suite, son
    coin bas droit la redimensionne. Les poignées prennent la main sur le
    défilement de la page (`EagerGestureRecognizer`), pas l'appui long, sinon on
    ne pourrait plus faire défiler une page couverte de cartes. Près du bord de
    l'écran, la page défile sous la carte tenue.
  - **Poussée** (`settleLayout`) : les cartes sont posées dans l'ordre de leur
    centre, chacune passe sous ce qu'elle recouvre puis remonte jusqu'à toucher
    une autre carte. La carte déplacée est rangée selon **son** centre : la
    descendre sur sa voisine les échange dès que son centre dépasse celui de la
    voisine. Une carte redimensionnée est rangée par son **haut**, sinon en
    s'élargissant elle passerait sous sa voisine au lieu de la pousser.
  - **Stockage** : `SiteIndicators.layouts`, une grille **par nombre de
    colonnes** (le téléphone et le bureau gardent chacun la leur), **hors** de
    l'`Indicator` : celui-ci est une clé de `indicatorDataProvider`, et
    redimensionner relancerait les requêtes. Clé JSON `layouts` **facultative**
    (une app plus ancienne range les cartes dans l'ordre de la liste). Enregistrer
    une grille remet la liste dans son ordre de lecture : une largeur jamais
    arrangée suit alors cet ordre. Une suppression retire la carte de toutes les
    grilles. En synchro, une grille entrante remplace celle de même largeur.
  - En mode « Organiser », **toutes** les cartes sont montrées, vides comprises :
    masquées, elles perdraient leur place. Hors édition, une carte masquée laisse
    remonter celles d'en dessous.
  - **Carte à taille imposée** (`IndicatorCard.fill`) : la courbe prend la hauteur
    qui reste sous le chiffre (`CardStat`, `CustomMultiChildLayout`), une liste
    (entonnoir, répartition) garde sa hauteur et la carte la coupe, sans signaler
    de débordement. Sous 48 px, la courbe disparaît. Sous 180 px de large,
    l'en-tête n'affiche plus le genre (« COMPTEUR »).
- **Sites** (`SitesIndicator`, fichier `part` `sites_indicator.dart`) : 1 à 6
  lignes, chacune = un site suivi (n'importe quel compte Umami, pas forcément
  celui qui porte le tableau), un libellé, et un filtre de référent : tous,
  « venus de » ou « sauf venus de » un domaine. Premier usage : GeoDaily
  (geodaily-app, geography sauf alldle.net, geography venus d'alldle.net).
  - Filtre `referrer=<domaine>` sur `/stats` et `/pageviews` = **égalité
    exacte** du domaine (vérifié : 75 visiteurs venus d'alldle.net, comme en
    base). Le domaine est normalisé à l'enregistrement (`normDomain`).
  - ⚠️ **« Sauf » se calcule par soustraction** (tous − venus de), jamais avec
    `referrer=neq.<domaine>` : `neq` écarte aussi les visites **sans**
    référent (vérifié sur geography : 243 au lieu de 511 − 75 = 436).
  - Une même requête (site, référent) sert toutes les lignes qui en ont besoin.
  - Rendu = un compteur découpé (`sitesCounterOf` → `CounterData.segments`),
    donc la carte des plateformes : courbe Total (somme des lignes), une courbe
    et une part par ligne.
- **Cartes sans données masquées** : voir « Source de métriques » plus bas
  (`hasDisplayableData`, ligne « N tableaux sans données · Afficher »).
- **Éditeur** : les suggestions (événements, propriétés, valeurs) portent sur
  30 jours fixes. Sinon, un événement rare n'en proposerait aucune sur
  « Aujourd'hui ». L'aperçu attend 600 ms après la dernière frappe, et le nom
  saisi ne fait **pas** partie de la clé du provider : renommer ne relance pas de
  requête.
- **Synchro** : clé `indicators` **facultative** dans le paquet `glance-sync`.
  ⚠️ `SyncCrypto.version` reste à 1 : une app plus ancienne lit une version
  inconnue comme un mauvais mot de passe, alors qu'elle ignore une clé en plus.
  La fusion se fait par id, comme pour les groupes, et **une suppression ne se
  propage pas**. Le **QR de transfert n'emporte pas les tableaux** : sa taille est
  plafonnée.
- **Pas de rétention** : le rapport `retention` d'Umami fonctionne, mais
  sous-estime d'un tiers à la moitié. Sa session est un hash IP + navigateur, à
  sel mensuel. Comparé à la base de geography le 2026-10-19 : J1 = 7,7 % contre
  11,4 %. Et il ne voit pas les joueurs déjà installés. Une rétention juste
  viendra d'une API d'agrégats côté site : voir « Source de métriques » plus bas.
- **Amorçage de développement** : `--dart-define=SEED_INDICATORS=geography
  --dart-define=SEED_INDICATORS_SITE=<id>` pose 4 indicateurs d'exemple (inerte
  sans ces defines).

### Source de métriques (API d'agrégats)

Un site peut exposer ses propres indicateurs, calculés sur sa base (rétention,
comptes…). Glance les affiche comme un 5ᵉ genre de tableau, « Métrique du site »
(`ExternalIndicator`). Le contrat est **générique** : rien de propre à un site
dans le code.
- **Documentation publique** : `store/site/docs/source-de-metriques.html` (FR) et
  `store/site/en/docs/metrics-source.html` (EN), liées depuis l'écran « Source de
  métriques » (`kMetricsDocUrl`, bouton « Comment ça marche ? »). ⚠️ À tenir à jour
  quand le contrat change : le code fait foi, pas ce fichier.
- **Contrat** (v1), `Authorization: Bearer <jeton>` :
  - `GET {base}catalogue` → `{version, indicateurs:[{id, libelle, description, unite, granularites}]}`.
  - `GET {base}series?ids=a,b&de=&a=&granularite=jour|semaine|mois&tz=` →
    `{version, series:[{id, points:[{t, valeur, numerateur, denominateur}]}]}`.
  - `unite` = `pourcentage` (0..100) ou `nombre`. `de`/`a` : dates locales
    inclusives, 400 jours max ; `t` = début du bucket ; un point par bucket, vides
    compris ; le premier peut commencer avant `de`.
  - Statuts : 404 source non configurée, 401 jeton absent ou faux, 400
    `{error:{code}}`. Toute `version` ≠ 1 est refusée (« Version d'API non prise
    en charge »). Le serveur met en cache 5 min.
- ⚠️ **`valeur: null` = non mesurable** (cohorte pas terminée, ou dénominateur < 5 :
  seuil de confidentialité du serveur). C'est un **trou**, jamais un 0 — quelle
  que soit l'option « trous » des taux — et ses effectifs ne comptent pas dans
  le taux global. Pour un `nombre`, null vaut 0 (un compteur n'est pas
  « non mesurable »). Taux global = Σnumérateur / Σdénominateur, masqué si
  Σdénominateur < 5 (`core/external_metrics.dart`, testé).
- **Heures** : une fenêtre horaire demande `granularite=heure` **seulement** si
  l'indicateur a `"heure"` dans ses `granularites` et n'a pas de délai ; sinon
  `granularite=jour` et la carte affiche un point par jour (`externalUnitOf`).
  En heures, `t` = « AAAA-MM-JJTHH:00 » local (sans fuseau), une heure par point,
  vides comprises (23 ou 25 points les jours de changement d'heure), 30 jours
  au plus (400 `plage_trop_longue`). `de`/`a` restent des jours : la source
  rend des journées entières, Glance ne garde que les heures de la fenêtre, et
  `totaux` porte alors sur ces journées entières. Le résultat porte sa
  granularité (`CounterData.unit`, `RatioData.unit`), que la carte suit.
  Convenu avec GeoDaily (2026-10-30) : `joueurs_actifs`, `nouveaux_joueurs`,
  `comptes_crees` ; heure de réception de la partie, donc la somme des heures
  d'un jour peut différer un peu du point du jour.
  `a` = le jour qui contient `w.end - 1 ms` (`end` est exclusif : pile à minuit,
  c'est la veille ; `metricsRangeFor`, testé). `semaine` n'est demandée que pour
  une métrique qui n'annonce qu'elle (cf. « Semaines » plus bas).
- **Stockage** : URL dans les prefs (`glance.metricsSources`), **jeton dans le
  secure storage** (`glance.metricsToken.<compte>.<site>`), jamais en prefs.
  `MetricsSourcesNotifier.remove` supprime aussi le jeton. L'URL s'accepte avec
  ou sans slash final, avec ou sans `https://`.
- **Client** : `data/providers/metrics_api.dart`, exceptions typées
  (`MetricsNotConfigured`, `MetricsBadToken`, `MetricsBadRequest`,
  `MetricsUnsupportedVersion`) dont le `message` s'affiche tel quel sur la carte.
  `indicatorDataProvider` ne relance pas ces erreurs (`retryUnlessMetricsError`) :
  sinon la carte resterait en squelette pendant la trentaine de secondes de relances
  par défaut de Riverpod. Un User-Agent de navigateur est posé (Cloudflare : 403 / 1010).
- **Carte** : libellé et unité sont **copiés du catalogue à la création** pour que
  l'en-tête se dessine avant la réponse du catalogue. En-tête « Métrique », corps
  comme un Taux (`numérateur / dénominateur`) ou un Compteur.
- **Pourquoi `external` n'est pas dans `supportedIndicatorsFor`** : la
  disponibilité dépend de la source du **site**, pas du fournisseur d'analytics du
  **compte**. Le sélecteur de genre (`IndicatorEditor._kinds`) et la visibilité de
  l'onglet (`siteHasMetricsSourceProvider`) la décident séparément.
- **Interface** : lien « Source de métriques » en bas de l'onglet (et dans l'état
  vide) → `ui/dashboards/metrics_source_screen.dart` (URL, jeton, « Tester » qui
  appelle `catalogue`, « Enregistrer », « Retirer la source »).
- **Synchro** : clé `metricSources` **facultative** du paquet `glance-sync`
  (`{site, url, token}`), `SyncCrypto.version` reste à 1 (même raison que
  `indicators`). Le jeton voyage dans le blob chiffré de bout en bout, comme les
  identifiants des comptes. Fusion par site (l'entrante gagne), une suppression
  ne se propage pas, et le **QR de transfert ne l'emporte pas**.
- **Délai de mesure (`delai_jours`)** : champ facultatif du catalogue (J1 → 1,
  J7 → 7, J30 → 30 ; absent ou 0 pour un `nombre`). La cohorte du jour J n'est
  mesurable qu'une fois J + délai terminé : sa valeur est **mesurée** à la date
  J + délai. Chaque point est donc **placé à sa date de mesure** : la carte
  demande les cohortes de `[début − d, fin − d]` (`metricsRangeFor(delayDays:)`) et
  `externalDataOf` range chaque point à `t + d`. L'axe reste **celui de la
  période choisie**, comme sur toutes les autres cartes (un décalage de fenêtre
  donnait un axe sans rapport avec la période, et une seule cohorte sur
  « Aujourd'hui »). Sur « 7 jours » (15 → 21 oct.), J7 montre les cohortes du 8 au
  14 oct. aux dates du 15 au 21.
  - Un point dont le jour de mesure n'est pas terminé (aujourd'hui) reste un trou,
    quoi que réponde le serveur ; ses effectifs ne comptent pas dans le total.
    Donc « Aujourd'hui » en J1 n'a rien de mesurable : « Pas encore mesurable sur
    cette période » (`RatioData.pending`, dénominateurs > 0 mais aucun point
    mesurable), pas « Aucune donnée ».
  - **En mois** : on demande des mois au serveur, on décale chaque bucket de `d`
    jours puis on le rattache au mois (`truncateBucket`). On ne regroupe pas des
    cohortes journalières côté client : le serveur agrège le mois entier, alors
    que chaque jour isolé tombe souvent sous le seuil de confidentialité. Limite :
    à partir de J28, deux mois voisins peuvent retomber dans le même bucket.
  - **Libellés** : « Mesurée sur les cohortes du 8 au 14 oct. » (ou « …sur la
    cohorte du 19 oct. »), bornes = première et dernière cohortes **mesurées** de
    la carte. Infobulle : « 20 oct. · cohorte du 13 oct. · 15,4 % » (en jours).
  - Le délai est lu **à l'exécution** dans le catalogue (`metricsCatalogueProvider`,
    en cache), pas figé dans l'`ExternalIndicator` : les cartes existantes en
    profitent et le serveur reste la source de vérité. Catalogue en échec (ou
    vieux serveur) → délai 0, et le catalogue n'est pas relancé (une relance
    garderait les cartes en squelette).
  - ⚠️ `now` se lit **dans** le provider : la clé de `indicatorDataProvider` ne
    change pas (cf. « Chargement infini »).
- **Familles** : le catalogue peut porter, par indicateur, `famille` et
  `libelle_famille` (facultatifs). Les membres d'une famille ne diffèrent que par
  leur `delai_jours` (J1, J7, J30). `metricFamiliesOf` les regroupe (membres triés
  par délai) ; l'éditeur propose d'abord les familles, puis les métriques sans
  famille. Un `ExternalIndicator` vise une métrique (`metric`) **ou** une famille
  (`family`) ; le membre est choisi **au calcul** : le plus grand délai qui tient
  **quatre fois** dans la fenêtre (`kFamilyWindowRatio`, `windowDays` arrondie
  au-dessus : « Aujourd'hui », « 24 h », « 7 jours » → J1, « 30 j » → J7,
  « 12 m » → J30), sinon le plus court (`chooseFamilyMember`, pure, testée).
  Pourquoi : une carte J7 sur « Aujourd'hui » n'a rien de mesurable, d'où six
  cartes vides ; une seule carte suit la période. ⚠️ Pas « le plus grand délai
  qui tient une fois » : sur « 30 j », J30 ne mesurait que des cohortes de 30 à
  60 jours (avant le lancement de geography, toutes à 0), donc une courbe plate.
  Une courbe plate n'est d'ailleurs jamais tracée (toutes valeurs égales → le
  chiffre seul). La carte porte le nom de la famille et la ligne
  « J7 · s'ajuste à la période ».
  - ⚠️ En JSON, une famille écrit **aussi** `metric` (= son membre de plus long
    délai), `label` et `unit` : `Indicator.fromJson` d'une app antérieure lit
    `metric` sans condition et planterait sinon. Elle affiche alors cette
    métrique réelle.
- **Onglet : les cartes sans données sont masquées** (tous types, pas l'aperçu de
  l'éditeur). `hasDisplayableData` (pure, `core/indicator_math.dart`) : taux sans
  dénominateur mesuré, compteur à 0 partout, entonnoir sans première étape,
  répartition vide. L'onglet lit les mêmes providers que les cartes (même clé,
  donc aucune requête de plus). Chargement → squelette ; **erreur → carte
  affichée** (il faut pouvoir la corriger). Une ligne « 3 tableaux sans données
  sur cette période · Afficher » les rend, jusqu'au prochain changement de
  période (leur menu ⋯ disparaît avec elles) ; tout masqué → « Aucun tableau n'a
  de données sur cette période ».
- **Cartes lisibles (tous les types)** : un graphique à moins de 2 points non nuls
  n'est pas dessiné (la carte garde son chiffre et ses lignes) ; sans point
  mesurable, seul le message ; un compteur à 0 partout affiche « 0 » et « Aucun
  événement sur la période », sans courbe plate. La ligne de contexte (requête,
  libellé) est omise quand elle répète le titre : toujours pour une métrique de
  site, sinon si elle ne diffère que par les séparateurs (` ÷ `/` / `, ` · `/` par `).
- **Retirer une source supprime aussi ses cartes « Métrique »** : sans elle elles
  afficheraient « Jeton refusé » pour toujours. La confirmation et le toast
  annoncent le nombre de tableaux emportés.
- **Données en retard (`donnees_jusqu_au`)** : champ facultatif du catalogue,
  « AAAA-MM-JJ », dernier jour publié par la source (stores : J-1 pour l'App
  Store, 3 à 7 jours pour Play). Les buckets d'après sont des **trous, même pour
  un `nombre`** (un jour pas publié n'est pas un jour à 0), hors des totaux ;
  la carte note « Données jusqu'au 18 oct. », et une fenêtre entièrement après
  la date dit « Pas encore publiées : … » (`Unpublished`, `externalDataOf`,
  testé). La date porte sur `t` de la série : avec un délai, la borne se place
  à `date + délai`, comme les points. Ne pas passer par `delai_jours`, qui
  décale les points comme des cohortes. Convenu avec la session de l'appli
  GeoDaily (ticket n° 5). Côté serveur, le bucket mois qui **contient** la date
  rend sa somme partielle dans `valeur` (comme le mois en cours des visiteurs) ;
  seul un bucket qui commence après vaut null. Premiers indicateurs :
  `installations_ios`, `mises_a_jour_ios` (rapport de ventes App Store, jour du
  Pacifique, 0 un jour sans vente).
- **Découpage par plateforme (`segments`)** : champ facultatif du catalogue,
  `[{id, libelle, estime}]`, sur un `nombre` seulement (premiers : `joueurs_actifs`,
  `nouveaux_joueurs` de GeoDaily, site / appli / alldle, depuis le 2026-10-30).
  Chaque point porte alors `segments: {id: n}`, et la série
  `totaux: {id: n}` = distincts sur toute la fenêtre. Convenu avec la session
  GeoDaily.
  - ⚠️ Un point **sans** clé `segments` est **inconnu**, pas zéro (la source ne
    savait pas encore découper) : chaque part y est un trou (`FlSpot.nullSpot`,
    `EventSeries.gaps`). `valeur` reste le vrai total distinct.
  - ⚠️ Les parts se calculent sur `totaux`, **jamais** sur la somme des points
    (un joueur actif deux jours compterait deux fois). Leur somme peut dépasser
    le total : un joueur peut passer par deux plateformes. La barre se lit donc
    en part de Σ`totaux`.
  - Carte (`SegmentsBody`) : courbes Total + une par part (légende cliquable), puis
    une barre par part sur la période ; `estime` ajoute « · estimé » au libellé.
    Tant qu'aucune part n'a de valeur (`hasSegmentData`), la carte reste un
    compteur simple. Une carte découpée démarre à 11 rangées dans la grille
    (la hauteur se décide sur la donnée reçue, pas sur l'indicateur).
- **Semaines (`granularites: ["semaine"]`, sans `jour` ni `mois`)** :
  `MetricDef.weeklyOnly`. Glance demande `granularite=semaine` (prioritaire sur
  heure/jour/mois), `de`/`a` restent des jours, et `externalDataOf(weekly: true)`
  range chaque point au **lundi** de son `t` (un bucket par lundi, calendaire :
  jamais `Duration(days: 7)`, un changement d'heure ferait tomber 23 h). Pas de
  `TimeUnit.week` : l'enum a ~17 switchs (Umami, Plausible, prévision) où une
  semaine n'a aucun sens, et la semaine n'existe que pour ces métriques. Le
  résultat porte `weekly: true` + `unit: day` (ses points sont des dates) ; axe
  « 5 oct. », infobulle « Semaine du 9 nov. · en cours » (`now` lu au tracé, pas
  dans une clé de provider). Une semaine qui n'a pas commencé n'est pas un bucket.
  Les semaines vides **en tête** de fenêtre ne sont pas tracées (sur « 12 m »,
  45 semaines à plat avant le lancement des ligues pour 6 de données) ; une
  semaine vide au milieu reste un zéro. Axe : quatre libellés (`axisLabelShown`),
  pas collés au dernier, gardés dans le cadre (`SideTitleFitInsideData`).
- **Agrégation (`agregation: "dernier"`)** : un `nombre` qui est un niveau (joueurs
  par ligue), pas un flux, ne s'additionne pas. `total` = valeur du **dernier
  bucket publié et terminé** (celui en cours seulement s'il est seul), les parts =
  celles de ce bucket (`totaux` ignoré), et `CounterData.latest` nomme ce bucket
  sous le chiffre. Absent ou inconnu → `somme`. Un taux l'ignore : Σnum/Σden reste juste.
  ⚠️ Un niveau se remplit pendant son bucket : le lundi 16/11, la semaine en cours
  comptait 89 joueurs contre 720 la veille. Le bucket en cours est donc tracé en
  **pointillé** (`lastInProgress` → `EventsChart.dashedLast`, un 2ᵉ jeu de barres
  sur les deux derniers points) et jamais résumé par le chiffre. Seul le graphique
  découpé (`EventsChart`) le fait : aucune métrique « dernier » sans segments à ce jour.
- **Couleurs de segments (`couleur`, `couleur_sombre`)** : `#RRGGBB` seulement, toute
  autre forme → null. Courbe, légende et barre d'une part partagent la même couleur
  (`darkColor ?? color` en thème sombre), à défaut la palette (`eventColorAt(i + 1)`).
- ⚠️ Le serveur refuse plus de 400 jours : `metricsRangeFor` ramène `de` à
  `a − 399 jours` (« Tout », période perso). Les buckets d'avant la borne restent
  vides : trou pour un %, 0 pour un nombre.

## API par fournisseur

### Umami (self-hosted, **v3** — vérifié sur `uuu.my-monkey.fr`)
- Auth : `POST /api/auth/login` {username,password} → `{token, user:{isAdmin,role}}`. Bearer réutilisé, re-login auto sur 401.
- **Liste des sites** : `/api/websites` ne renvoie **que** les sites possédés/partagés → un compte **admin** doit passer par **`/api/admin/websites`** (routage selon `isAdmin`).
- `/api/websites/:id/stats` → nombres **plats** `{pageviews,visitors,visits,bounces,totaltime}` **+ `comparison`**, qui contient la période précédente de même durée (vérifié au chiffre près contre un appel manuel). Le 2ᵉ appel d'avant a disparu ; le repli reste en place si le champ manque.
- `/api/websites/:id/daterange` → `{startDate, endDate}` : la vraie plage de données du site.
- `/api/websites/:id/pageviews?unit=&timezone=` → `{pageviews:[{x,y}], sessions:[{x,y}]}`, `x` = `"YYYY-MM-DD HH:MM:SS"`. On remplit des buckets continus. **`sessions` = visiteurs uniques par bucket, pas les visites** (cf. gotchas).
- `/api/websites/:id/active` → `{visitors:N}`.
- `/api/websites/:id/metrics?type=` — 17 dimensions vérifiées sur l'instance : `path` (⚠️ pas `url` en v3), `entry`, `exit`, `title`, `referrer`, `channel`, `query`, `browser`, `os`, `device`, `screen`, `country`, `region`, `city`, `language`, `event`, `tag`. ⚠️ `region` et `city` répondent 200 mais **vides** sur `uuu.my-monkey.fr` : l'instance n'a pas de base GeoLite City (0 ligne sur 33 637 sessions). Le paramètre `metric=views|visitors` n'existe pas : les valeurs sont toujours des **visiteurs uniques**.
- `unit=` de `/pageviews` accepte `hour|day|month|year` — **pas `week`**.
- **Tableaux** (vérifié sur l'instance 3.3.0, le 2026-10-20) :
  - `/events/series?event=&epfN=` → `[{x: nom, t, y}]`.
  - `/event-data/properties?event=` → `[{eventName, propertyName, dataType, total}]`.
  - `/event-data/values?event=&propertyName=` → `[{value, total}]`.
  - `POST /api/reports/funnel` → par étape, `{visitors, previous, dropped, dropoff, remaining}`.
- ⚠️ Cloudflare devant l'instance renvoie **403 / 1010** à un client sans
  User-Agent de navigateur ou de curl (urllib Python, par exemple). Ça compte pour
  les scripts de sonde, pas pour l'app.

### Umami Cloud (même `UmamiProvider`, implémenté d'après la doc — à valider avec une vraie clé)
- Un compte Cloud reste `ProviderKind.umami` : c'est `baseUrl == https://api.umami.is` (`UmamiProvider.isCloud`) qui bascule le mode. Pas de nouveau `ProviderKind` : tout ce qui vise Umami (tableaux, indicateur « Sites », `supportedIndicatorsFor`) vaut aussi pour Cloud sans rien toucher. Une app plus ancienne qui reçoit ce compte par la synchro tente un login et affiche une erreur sur ce compte seul.
- **Pas de login** : `cloud.umami.is/api/auth/login` répond **404** (vérifié le 2026-11-03). Une clé API (`creds['apiKey']`) dans l'en-tête `x-umami-api-key`, posée dans les `BaseOptions` ; sans clé, l'API répond 400 « No API key specified. ». Un 401 n'est pas rejoué (une clé ne se rafraîchit pas).
- **Chemins sous `/v1`** au lieu de `/api` (`_api`), le reste est identique. Pas de route admin ; `includeTeams=true` sur `/v1/websites` pour les sites d'équipe.
- **Pas d'icônes navigateur/OS** : `cloud.umami.is/images/…` répond 404, donc `instanceBaseProvider` rend null pour un compte Cloud.
- ⚠️ **`/metrics` est rangé par heure** : une fenêtre qui ne contient pas le début d'une heure rend `[]` (vérifié le 2026-11-07 : 3 visiteurs dans `/active`, rien sur 5 ou 30 min, tout depuis l'heure pile). Les périodes de Glance sont alignées sur la grille, donc seul « En direct » était touché : il passe par `/v1/realtime/<site>` (événements horodatés, sessions distinctes des 5 dernières minutes par page). L'auto-hébergé garde `/metrics`.
- ⚠️ **L'API d'Umami Cloud est réservée aux plans payants** (Pro à 20 $/mois, essai de 14 jours ; vu le 2026-11-03 sur un compte Hobby : « API access requires a Pro plan »). Un compte gratuit ne peut pas créer de clé, donc pas utiliser Glance : l'aide du champ le dit.
- Écran d'ajout : choix « Auto-hébergé / Umami Cloud » sous le fournisseur ; Cloud n'affiche que « Clé API » (`credentialFieldsFor(umamiCloud: true)`). Une adresse `*.umami.is` saisie en auto-hébergé est refusée avec un message qui renvoie vers ce choix (`looksLikeCloud`). Le compte s'intitule « Umami Cloud » (`Account.title`).

### Plausible (Stats API v2, implémenté d'après la doc — à valider sur instance)
- `POST /api/v2/query` Bearer, `{site_id, metrics, date_range, dimensions:['time:day'|'event:page'|…], timezone}`.
- Un compte Plausible = **un domaine** (`site_id`) : la Stats API ne liste pas les sites.
- Temps réel : `GET /api/v1/stats/realtime/visitors?site_id=`.

## Dev / test sur simulateur

```bash
# lancer
flutter run -d <udid-simulateur-ios>

# amorçage rapide d'un compte (évite de re-saisir le formulaire) — defines inertes sinon
flutter run -d <udid> \
  --dart-define=SEED_UMAMI_URL=uuu.my-monkey.fr \
  --dart-define=SEED_UMAMI_USER=<user> \
  --dart-define=SEED_UMAMI_PASS=<pass> \
  --dart-define=SEED_UMAMI_SITES=<id1,id2,...>   # optionnel, sinon tous

# Umami Cloud : la clé API remplace URL + identifiants
flutter run -d <udid> --dart-define=SEED_UMAMI_CLOUD_KEY=<clé>
```

- Piloter le simulateur : **idb** (`idb ui tap/text/swipe --udid …`), coordonnées en **points logiques** (= pixels du screenshot / 3 sur @3x). Screenshots via `xcrun simctl io <udid> screenshot`.
- ⚠️ **Xcode 27 casse idb.** `SimulatorKit.framework` est passé de
  `Contents/Developer/Library/PrivateFrameworks` à `Contents/SharedFrameworks`, et
  `idb ui tap` échoue même avec `DEVELOPER_DIR`. Pour vérifier un écran sans clic :
  - une modification temporaire non commitée qui ouvre l'écran au lancement ;
  - `flutter run` avec l'entrée standard sur un fifo : `mkfifo f; (tail -f /dev/null > f &); flutter run … < f` ;
  - `echo r > f` pour recharger, `echo R > f` pour redémarrer, `echo q > f` pour quitter.

  Les parcours (taper, saisir) passent par des tests de widgets. Même cause pour
  le build : `flutter build ios --simulator` échoue (bug `lipo` ci-dessous), alors
  que `flutter run -d <udid>`, qui ne compile qu'une architecture, passe.
- iOS deployment target **15.0** (pbxproj ; le `post_install` du Podfile qui le forçait n'existe plus).
- **Plugins via Swift Package Manager.** **iOS n'a plus CocoaPods du tout** (2026-08-16 : `pod deintegrate`, `Podfile`/`Podfile.lock`/`Pods/` supprimés, `#include?` retirés des xcconfig, référence Pods sortie du workspace) — tous ses plugins sont des Swift Packages. **macOS garde un pod** : `auto_updater_macos` (Sparkle) ne supporte pas SPM, d'où un `pod install` encore joué et un `Podfile.lock` réduit à ces deux-là. Ne pas remettre `flutter config --no-enable-swift-package-manager` : les deux pbxproj référencent `FlutterGeneratedPluginSwiftPackage`. Versions RevenueCat figées par les `Package.resolved`, commités des deux côtés.
- ⚠️ **Les cibles widget n'héritent d'aucun xcconfig** (le projet n'en fournit pas) : leur `baseConfigurationReference` pointe explicitement le xcconfig généré par Flutter, sans quoi `$(FLUTTER_BUILD_NUMBER)` / `$(FLUTTER_BUILD_NAME)` sont vides et la version de l'extension doit être écrite en dur — c'est ainsi qu'elle avait dérivé (widgets en 1.6.1, builds 11 et 3, pendant que l'app était en 1.8.0+14). Vérifier après une release : `PlistBuddy -c "Print :CFBundleVersion"` sur l'app **et** sur le `.appex`.
- ⚠️ **Xcode 27 (stable depuis octobre 2026) casse le build macOS universel avec Flutter 3.44.** Son `lipo` refuse `-verify_arch arm64 x86_64` (« requires exactly one input file ») ; `thinFramework` (`flutter_tools/…/build_system/targets/darwin.dart`) en fait un échec au message trompeur — « Binary … does not contain architectures "arm64 x86_64" » suivi d'un `lipo -info` qui montre les deux. Corrigé en amont dans **Flutter 3.47** (commit `879ec7d5750`, #188625). Tant que le projet reste en 3.44 : `git -C <sdk> cherry-pick -n 879ec7d5750 && rm <sdk>/bin/cache/flutter_tools.stamp`, builder, puis `git -C <sdk> reset -q HEAD -- packages/flutter_tools && git -C <sdk> checkout -- packages/flutter_tools` (fait pour la 1.10.1). Un wrapper `lipo` dans le `PATH` ne marche pas : Xcode réinitialise le `PATH` de ses phases de script. ⚠️ Toujours vérifier `CFBundleShortVersionString` du `.app` avant de signer : un build raté laisse l'ancienne version dans `build/`, que la suite signe et notarise sans broncher.

### Instance de test
Umami `uuu.my-monkey.fr` (dev-cookie). Un utilisateur **service** dédié `glance` (role admin, lecture) a été créé **directement en base** (bcrypt via `bcryptjs`, insert Postgres `umami-db`). C'est un compte technique — pas le compte perso de Maxim.

## Motion & feedback (depuis 1.6.2)

- **Tokens** : `theme/motion.dart` (`kMotionFast/Base/Slow`, `kCurveOut/OutCubic`) — toute nouvelle animation les utilise, pas de durées en dur.
- **Widgets** (`ui/widgets/motion.dart`) : `GlanceSwap` (fondu+glissement entre sous-arbres, keyer l'enfant), `GlanceFadeIndexedStack` (onglets animés, état préservé), `GlanceReveal` (sections conditionnelles dépliées — les espacements conditionnels vivent DANS le child).
- **Toasts** : `showGlanceToast(context, msg, {kind})` (`ui/widgets/toast.dart`) — overlay racine via `glanceNavKey`, appeler **avant** un éventuel `Navigator.pop`. Toute action qui réussit silencieusement doit en montrer un.
- `showGlanceModal` : slide-up mobile par défaut, `fullscreenDialog: false` pour l'étape 2 d'un flux ; desktop = fade+scale, barrier atténué en modale-dans-modale.
- **Feuille ou pop-up** : `showGlanceSheet` (`ui/widgets/adaptive_sheet.dart`) est le **seul** point d'entrée pour un menu ou un choix court — feuille du bas sur téléphone, pop-up centré (400 px, fondu+échelle comme `showGlanceModal`) à partir de `kDesktopBreakpoint`. Jamais de `showModalBottomSheet` ailleurs. Le contenu ne pose pas de poignée de feuille quand `isDesktopWidth(context)`, et rend une colonne qui se contente de sa hauteur.
- **Période « Perso »** : `pickCustomPeriod` (`ui/widgets/custom_range_picker.dart`), un seul helper pour accueil, détail et bureau. `showDateRangePicker` prend la taille de `MediaQuery` en mode calendrier (donc plein écran) : le `builder` lui fait croire que la fenêtre fait 400×600 (moins 16 px de marge) et l'habille de la palette.
- **Tester la connexion** (menu d'un compte, `ui/settings/account_menu.dart`) : repart d'un fournisseur neuf (`ProviderRegistry.fresh`) puis recharge santé, sites et statistiques du compte (`state/account_connection.dart`). `ProviderRegistry.forAccount` ne garde **jamais** un `Future` en échec : sinon un Keychain refusé ou un réseau coupé au lancement laissait le compte en erreur toute la session.

## Gotchas rencontrés

- **Un seul élément du trousseau : `SecretVault`** (`data/repository/secret_vault.dart`, `secretVaultProvider`). Sur macOS (trousseau legacy), chaque élément a sa propre ACL donc sa propre invite de mot de passe, et les lectures concurrentes du démarrage les empilaient (ticket n° 17). Tous les secrets (identifiants des comptes, jetons des sources de métriques, mot de passe et jeton de synchro) vivent donc dans `glance.vault`, un JSON `{clé: valeur}` chargé **une seule fois** par lancement (un `Future` partagé, un échec n'est pas gardé) ; les écritures sont en file. ⚠️ Plus personne ne touche `secureStorageProvider` hors du coffre. Au premier chargement, les anciens éléments sont recopiés dans le coffre puis supprimés (rien n'est supprimé si l'écriture du coffre échoue) : les anciennes invites s'affichent une dernière fois. ⚠️ Ils sont lus **un par un, par leur nom** (`legacySecretKeys`, déduits des comptes et des sources en prefs), jamais par `readAll` : sur le trousseau legacy de macOS, `kSecMatchLimitAll` + `kSecReturnData` répond errSecParam (-50), vérifié le 2026-11-02, et la migration n'aboutirait jamais.

- **⚠️ `TickerMode` + animations implicites = gel** : couper `TickerMode(enabled: false)` sur un sous-arbre dont une animation implicite (`AnimatedOpacity`…) est en cours la fige à sa valeur courante — l'écran « sortant » reste peint en surimpression. Toute transition de visibilité d'un sous-arbre sous TickerMode doit être pilotée par un contrôleur du **parent** (cf. `GlanceFadeIndexedStack`). Symptôme vécu en 1.6.2 : écrans superposés au changement d'onglet, uniquement dans le sens retour (non couvert par le test simulateur initial — tester les deux sens).

- **Chargement infini du détail** : `_window` calculé à chaque build avec `DateTime.now()` → la clé de `FutureProvider.family` changeait en continu → reload en boucle. Fix : figer `_window` dans l'état (recalcul uniquement au changement de période / refresh). Toute fenêtre passée à une `family` doit être stable entre les builds.
- **`Cannot remove from an unmodifiable list`** : `Account.decodeList` renvoie `growable:false` ; `loadAccounts()` doit renvoyer une copie modifiable.
- **Delta « explosif »** : quand la période précédente ≈ 0 (Umami récemment ajouté), le % explose. Au-delà de +400 %, `DeltaText` bascule en multiplicateur « ×N ».
- Umami v3 : `type=path` (pas `url`) ; sites admin via `/api/admin/websites`.
- **⚠️ dart:io ne suit aucune redirection sur un POST** (sauf 303) : une instance saisie en `http://` ou sans `www`, que son proxy renvoie en 308 vers l'adresse canonique, faisait échouer le login Umami (« Erreur 308 du serveur »). `FollowRedirects` (`data/providers/follow_redirects.dart`, testé sur un vrai serveur) rejoue la requête et adopte la nouvelle origine pour la session — jamais de https vers http.
- **⚠️ Le `guard` de `_buckets` tronquait la FIN de la série** (les données les plus récentes) sans lever d'erreur. Il lève maintenant : une série tronquée ressemble à un trou de collecte, une erreur se voit.
- **⚠️ `sessions` de `/pageviews` = visiteurs *uniques*, PAS les visites.** Vérifié sur toutes les instances/granularités : la série `sessions` de `/api/websites/:id/pageviews` est *strictement égale* aux `visitors` de `/stats` par bucket (une personne = 1 session/bucket). Donc `SeriesPoint.visitors` (courbe verte) vient de `sessions` et `SeriesPoint.pageviews` (gris) de `pageviews`. Ne PAS croire « sessions = visites » (ça donnerait deux courbes identiques). Les **visites** (`visit_id`, navigations distinctes) sont un autre nombre (≥ visiteurs) mais **Umami ne les expose pas en série** — et par bucket fin (heure) elles = visiteurs, l'écart (visites totales > visiteurs) ne venant que de la déduplication inter-bucket. On a donc choisi de **ne PAS tracer les visites** (redondantes) ; elles restent en résumé (`StatsSummary.visits`, carte KPI du détail). Si un jour on veut la courbe : 1 appel `/stats` par point (reconstitution) — cf. historique git.

## Pas encore fait

- Déploiement / distribution (pas de `.monkey` — c'est une app mobile, pas un site).
- Fathom (interface prête, `FathomProvider` = stub).
- Plausible : implémenté mais non validé sur une vraie instance.
- Notifications (pic de trafic / rapport quotidien) : UI présente, back non branché.
