# Journal de développement — Moteur de colonie

Notes de chantier accumulées pendant le développement de la branche.

- 2026-12-17 07:50 — réglage: évaporation des pistes mesurée sur 8 graines
- 2026-12-17 08:10 — mesure A/B recrutement piste: carte normale, 30k ticks
- 2026-12-17 08:31 — mesure A/B source unique à 14 cases, 12k ticks
- 2026-12-17 08:51 — durée de vie aléatoire par fourmi: test de désynchronisation
- 2026-12-17 09:12 — cap validé au centre de case (dir_open): relecture ABI pile
- 2026-12-17 09:32 — demi-tour sur la même ligne en cas de blocage: cas mur
- 2026-12-17 09:53 — vitesse diagonale normalisée 1,06: non-régression corner-cut
- 2026-12-17 10:13 — mort réelle (alive) + réutilisation des slots: revue
- 2026-12-17 10:34 — castes: reine immobile dans sa chambre, soldats en patrouille
- 2026-12-17 10:54 — cycle larvaire: adulte à 128 ticks, nourrices priorisées
- 2026-12-17 11:35 — cache brood_cells: suppression du scan 1600 cases par livraison
- 2026-12-17 11:56 — entretien quotidien + journal d'événements (anneau de 3)
- 2026-12-17 12:16 — œuf de secours de la reine sous 30 individus
- 2026-12-17 12:37 — climat: saison/heure -> température, ponte arrêtée < 12 °C
- 2026-12-17 12:57 — orientation par intégration de trajet + erreur d'odomètre
- 2026-12-17 13:18 — reconnaissance du nid à 3 cases: seuil vérifié
- 2026-12-17 13:38 — champs de flux BFS pour la circulation dans le nid
- 2026-12-17 13:59 — faim individuelle, repas dans le stock, mort de faim
- 2026-12-17 14:19 — répartition des tâches par âge: nourrices/fouilleuses
- 2026-12-17 15:00 — dépôt proportionnel à la qualité de la source
- 2026-12-17 15:21 — éclaireuses: ignore parfois la piste (exploration)
- 2026-12-17 15:41 — dig_plan: site libre le plus proche du centre de chambre
- 2026-12-17 16:02 — capacité stock 50/case, couvain 7/case: calculs vérifiés
- 2026-12-17 16:22 — chantier repris par un ouvrier oisif si le creuseur meurt
- 2026-12-17 16:43 — occ_update: compteur d'occupation par case
- 2026-12-17 17:03 — cand_weight congestion K/(K+occ), K=4: mesure amoindrie
- 2026-12-17 17:24 — rayon de rôde des oisives proportionnel à la population
- 2026-12-17 17:44 — alerte nid: ne pas relancer à chaque butin si stock plein
- 2026-12-17 18:05 — piste saturante au-delà de 600: correction du poids
- 2026-12-17 18:46 — odeur de la pile déposée: niveaux 3/2/1 à 2 cases
- 2026-12-17 19:06 — suivi nourriture déposée: repérée/mi-parcours/vidée
- 2026-12-17 19:27 — conservation nourriture sur 1M ticks: écart vérifié
- 2026-12-17 19:47 — alignement pile 16 avant call: passe de revue complète
- 2026-12-17 20:08 — TILE_IDX: dest != ty partout, chasse aux écrasements
- 2026-12-17 20:28 — géométrie monde 40x40: canaris de fin de tableau
- 2026-12-17 20:49 — reproduction: coût REPRO_COST suivi par food_spent
