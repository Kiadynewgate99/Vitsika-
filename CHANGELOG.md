# Changelog — revue technique + nouvelle interface

## LOT 1 — carte libre, nourritures variées, saisons et pluie (24/12/2026)

Branche `feat/lot1-calendar-weather`. Chaque mécanique a une conséquence mesurable et un test.

- **Calendrier jour par jour** : le HUD affiche `Jour N` (continu, dès le jour 1) + saison et jour dans
  la saison ; « Année » supprimé. Helpers partagés `calendar_day` / `season_of_day` / `season_index` /
  `day_in_season` dans `engine/colony.asm` (bornes testées).
- **Carte explorable et déplaçable** : glisser de souris maintenu pour déplacer la vue (le README le
  promettait mais rien ne bougeait), clic sur la minicarte pour recentrer (`minimap_focus` +
  `cam_focus`), flèches conservées. Testé dans `tests/ui_check.c`.
- **Nourritures variées** (`FK_SEEDS/INSECT/CARCASS/FRUIT` + `FK_PILE`) : la qualité portée par une
  fourmi et son temps de collecte dépendent du type (graines q3/6 ticks, insecte q6/8, carcasse q8/12,
  fruit q5/8) ; spawn pondéré par saison (`spawn_food_pick`). Sprites générés (insecte, carcasse, fruit).
- **Pourriture** (`food_rot_tick`, toutes les 64 ticks) : la nourriture naturelle perd des unités selon
  son type, plus vite sous la pluie et au chaud, jamais gelée ; compteur `food_spoiled`.
  La pile déposée par le joueur ne pourrit pas. Conservation 1 M vérifiée avec les unités gâtées.
- **Météo et pluie complète** (`engine/weather.asm`, RNG séparé déterministe) : tirage quotidien
  (pluie 35 % printemps/automne, 15 % été, 10 % hiver), fenêtre horaire et intensité 1..3.
  Effets mesurés : −4 °C, fourrage de surface bloqué, pistes lavées (0,70× de piste restante
  après 120 ticks), pourriture accélérée. Rendu de traits de pluie en surface + libellé HUD
  « Pluie » / « Dégagé ».
- Effet net (1 M de ticks) : pic 730 → 870, livraisons 19 322 → 21 670, naissances 5 967 → 6 911,
  morts de faim 13 → 5, santé 90 % → 94 %. À 100k ticks, la pluie et la collecte par type ralentissent
  le fourrage (4 059 → 3 916 livraisons ; 300 livraisons en 9 026 → 14 102 ticks en moyenne).

Reste au backlog (voir PLAN.md) : humidité jouable/canicule/neige, nécrophorie, prédateurs,
boutons de gestion grisés, lumière dynamique et zoom caméra.

## LOT 0 — suppression des comportements validés à tort (24/12/2026)

Règle adoptée : *every mechanic must have a measurable consequence on the colony* —
un correctif = une branche, un commit focalisé, un test déterministe, une mesure avant/après.

- **Logement = `U_ROOM` uniquement** (`fix/housing-capacity`) : `chambers_recount` comptait toutes les
  cases creusées comme logement. Désormais tunnels/stockage/couvain/reine = 0, salles = 10/case.
  Pic 1 M : 1 469 → 730 (= logement réellement creusé).
- **Bug `nurse_transit` des nourrices recrutées** (`fix/nurse-transit`, découvert via le test 1 M) :
  une nourrice au fourrage mourant décrémentait le pipeline stock→couvain à tort.
- **Navigation surface/souterrain réelle** (`fix/underground-navigation`) : `ANT.layer`, légalité de
  mouvement et champs BFS par couche, transitions à l'entrée du nid, rendu filtré par couche.
  Le `flow_nest_surf` ramène les fourragères à la case d'entrée exacte.
- **Flows reconstruits après excavation** (`fix(flows)`) : sans cela, les fourmis entrées dans une
  nouvelle chambre y restaient piégées (colonie à 30 vivants après 1 M de ticks).
- **Diffusion des deux champs de phéromones** (`fix(phero-diffusion)`) : le champ nourriture diffuse
  par double tampon symétrique, cadence 1/32 ticks (mesuré : 4 454 livraisons/100k ticks, mieux
  qu'avec (3 861) ou sans (4 184) diffusion).
- **Statistiques de dépôt par dépôt** (`fix(drop-stats)`) : `drop_total`/`drop_delivered` remis à zéro
  à chaque nouveau tas (avant : cumulatifs).
- **Événements décès/famine** (`fix(corpse-events)`) : `EVT_DEATH` poussé à chaque mort (rendu dédié
  au journal), `EVT_FOOD_LOW` une fois sous 1/8 de capacité, réarmé au-dessus de 1/2.
- **Nettoyage** (`fix(cleanup-constants)`) : constantes mortes supprimées (`LARVA_TICKS`, `UPKEEP_DIV`,
  `FOOD_CAP`, `HOME_BIAS`, `REPRO_COST`), doublon `BTN_FEED`, commentaire `EXPLORER_ODDS` corrigé (1/16).
- **Fourmis chargées plus lentes** (`fix(loaded-speed)`) : 0,87× la vitesse à vide, mesuré par le test
  de mouvement ; livraisons 100k : 4 454 → 4 059 (−9 %).

État après LOT 0 (1 M de ticks) : pic 730, 714 vivantes, 19 322 livraisons, 5 967 naissances,
13 morts de faim, santé 90 % — voir `docs/BENCHMARKS.md`.

## Moteur (engine/)
- **Bug majeur : les fourmis ne décidaient plus rien.** Elles naissaient avec un décalage hors grille et ne
  passaient jamais par un centre de case, seul endroit où elles décident. Seules les fourmis « recyclées »
  au nid (centre exact) fonctionnaient : les livraisons étaient surtout un artefact du recyclage.
  Désormais : naissance sur un centre de case, cap validé au centre (`dir_open`), demi-tour sur la même
  ligne en cas de blocage. Test : jamais plus de 11 ticks sans passer par un centre.
- Diffusion des phéromones à double tampon (l'ancienne passe en place dérivait vers le bas-droite).
  Test de symétrie 4 axes (échoue sur l'ancien code).
- Vitesse diagonale normalisée (1,06 au lieu de 1,41) ; plus de passage en diagonale entre deux pierres.
- Vraie mort (`alive`), durée de vie aléatoire par fourmi (plus de mort synchronisée), réutilisation des slots.
- Castes : reine (1, immobile dans sa chambre), soldats (patrouille autour du nid), ouvrières.
- Cycle larvaire : nourriture -> larve -> adulte (1 par 128 ticks). `brood_cells` mis en cache
  (fini le scan de 1600 cases à chaque livraison).
- Entretien quotidien de la colonie, jour/saison dérivés de `sim_ticks`, journal d'événements (anneau de 3).
- Œuf de secours de la reine sous 30 individus (sinon 3 graines sur 10 s'éteignaient).
- Tests : 1 M de ticks avec conservation exacte de la nourriture (livrée = stock + couvain + mangée).

## Interface (rendering/)
- `render_frame` n'appelait pas les panneaux existants et remplissait tout l'écran : réparé.
- Nouveau `rendering/hud.asm` : barre d'outils, date, réserve, panneau Colonie, journal, barre du bas,
  minicarte avec cadre caméra, infobulle. Police serif anti-aliasée avec accents et icônes pixel-art
  générées par `tools/gen_assets.py` (-> `assets/`).
- `render_compose` sépare la composition de la présentation SDL : `make tools/shot` produit une capture
  PPM sans fenêtre.

## Non fait
- Vue en coupe (terrain + souterrain dans le même bloc) ; construire/détruire/améliorer (boutons grisés).

## R2 — recrutement (réglages mesurés)
A/B « avec / sans suivi de piste » (même code, poids de phéromone forcé à 0) :
- carte normale, 30 000 ticks, 8 graines : 878 contre 687 livraisons (+28 %) ;
- source unique à 14 cases, 12 000 ticks, 12 graines : 326 contre 234 (+39 %) ;
- avant réglage (gain 9, évaporation 1/128) l'effet n'était que de +6 à +10 %.

## Plafond de population supprimé
`MAX_ANTS` (250) n'est plus qu'une borne technique (8192). Sans plafond la colonie monte à ~1 400 individus
(pic 1 486 sur 976 jours) et s'y stabilise : la limite est la fécondité de la reine (un oeuf toutes les 50
ticks, arrêtée sous 12 °C) multipliée par la durée de vie. La nourriture ne limite pas encore (le stock reste
au maximum de 600). Rendu : 2,5 ms par image avec 1 380 fourmis ; suite de tests : 38 s.

## Lisibilité des amas
- Simulation : `occ_update` compte les fourmis par case ; un `cand_weight` pondéré par la congestion
  (poids x K/(K+occ), K=4) étale la colonie ; le rayon de rôde des oisives grandit avec la population.
  À ~1 400 fourmis : part des fourmis sur des cases à >= 10 fourmis 59 % -> 0,7 %, max par case 67 -> 10.
- Rendu : tri en profondeur (tri par comptage sur x8+y8), léger décalage visuel propre à chaque fourmi,
  compteur affiché au-dessus d'une case qui garde >= 14 fourmis.

## Animation des fourmis
Repos (timers de ramassage, dépôt, repas, soin), marche, course (retour au nid), portage, reine ; cadavres
animés (frames die) pendant 600 ticks. Chaque fourmi a sa phase : plus de colonie qui marche au pas.

## Creusement et vue souterraine
- `dig_plan` / `dig_finish` (colony.asm) : besoin d'espace -> site -> ouvrier oisif (ST_GO_DIG, ST_DIG) -> case creusée.
  Capacités : stock 50/case, couvain 7/case ; sur 976 jours le stock passe de 12 à 48 cases (capacité 2 400).
- Si le creuseur meurt, le chantier est repris par un autre.
- Vue souterraine : même moteur de relief que la surface (plus de vue plate), terre pleine + galeries.

## Nourriture déposée et transport organisé
Mesure : tas de 200 unités à 13 cases du nid, matin de printemps, médiane de 10 graines.
- tout désactivé (ni odeur, ni pistes, ni rappel des nourrices) : vidé en 23 776 ticks ;
- avant réglage des pistes : 8 512 ; après (S8 plafond 1600, piste sans diffusion, évaporation 1/1024, dépôt x3) : 5 848 (moitié rentrée à 2 925).
Corrigé : l'alerte du nid se relançait à chaque butin riche, donc un stock plein n'arrêtait jamais la collecte (stock 8 644 pour une capacité de 2 550) ; le poids de piste saturait (au-delà de 600 il retombait à 300) donc aucune piste n'était préférée ; la piste diffusait en bande plate de 3 cases.
