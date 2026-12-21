# Journal de développement — Tests & qualité

Notes de chantier accumulées pendant le développement de la branche.

- 2026-12-21 07:49 — harnais: canaris mémoire de fin de tableau
- 2026-12-21 08:08 — test world_gen: nid (20,20), nourriture ~1900
- 2026-12-21 08:27 — test spawn_food_cluster: 50..119 + saturation 255
- 2026-12-21 08:46 — test env_tick: régénération après épuisement
- 2026-12-21 09:05 — test phéromones: bornes, évaporation, diffusion
- 2026-12-21 09:24 — test diffusion symétrique 4 axes (échoue sur l'ancien code)
- 2026-12-21 09:43 — test iso/caméra: 1600 aller-retours + clamp
- 2026-12-21 10:02 — test climat: saisons et cycle jour/nuit
- 2026-12-21 10:21 — test flux BFS: cohérence des 4455 tuiles
- 2026-12-21 10:40 — test creusement parallèle: 3 tuiles, 3 ouvriers
- 2026-12-21 11:00 — test nouvelle chambre: connectivité complète
- 2026-12-21 11:19 — test dépôt nourriture: 200/200 livrées, alertes
- 2026-12-21 11:38 — test nourrice nourrit la larve (stock -1)
- 2026-12-21 11:57 — test cycle de vie: castes, famine, vieillissement
- 2026-12-21 12:16 — test recrutement A/B: dépôt riche/pauvre, proche/lointain
- 2026-12-21 12:35 — test vitesse: 300 livraisons en ~7559 ticks (6 graines)
- 2026-12-21 12:54 — test mouvement: jamais hors grille, 0 corner-cut
- 2026-12-21 13:13 — test congestion: max par case après pondération
- 2026-12-21 13:32 — test 1M ticks: conservation exacte de la nourriture
- 2026-12-21 14:10 — test ui: 436/436 centres de tuiles pickés exactement
- 2026-12-21 14:30 — test rig: 46x2 frames, alpha binaire, pivot ancré
- 2026-12-21 14:49 — harnais C: wrappers multi-registres System V
- 2026-12-21 15:08 — shot.c: stubs SDL, composition sans fenêtre
- 2026-12-21 15:27 — CI: build ubuntu + make test sur PR
- 2026-12-21 15:46 — non-régression: écart 0 entre livré et stock+couvain+mangé
- 2026-12-21 16:05 — graines fixes: résultats reproductibles bit à bit
- 2026-12-21 16:24 — temps de suite suivi: ~83 s pour 1M ticks + UI
- 2026-12-21 16:43 — headless 100k: smoke test rapide en CI
- 2026-12-21 17:02 — valgrind spot-check sur 100k ticks
- 2026-12-21 17:21 — canari pile: alignement 16 vérifié par crash-test
- 2026-12-21 17:40 — test œuf de secours sous 30 individus
- 2026-12-21 18:00 — test alarme stock plein: plus de collecte infinie
- 2026-12-21 18:19 — test chantier repris après mort du creuseur
- 2026-12-21 18:38 — test cadavre 600 ticks puis réutilisation du slot
- 2026-12-21 18:57 — relecture harnais: aucun UB, -Wall -Wextra propre
- 2026-12-21 19:16 — check_rig.py : dimensions et pivot bloquants
