# Benchmarks — Vitsika (FORMIC)

Mesures **réelles**, exécutées le **24/12/2026** après le LOT 0 (correctifs de fidélité).
Protocole reproductible : les commandes sont données pour chaque ligne.

## Environnement

| | |
|---|---|
| OS | Linux 7.0.0-48-generic (Ubuntu, x86-64) |
| CPU | Intel Core i5-3210M @ 2,50 GHz (2 cœurs / 4 threads) |
| Assembleur | NASM 3.01 |
| SDL | 2.32.10 (`pkg-config --modversion sdl2`) |
| Compilateur (harnais) | gcc `-O2 -Wall -Wextra -std=c11`, liaison `-no-pie` |
| Binaire `./vitsika` | 997 Ko |

## Résultats

| # | Charge | Commande | Temps | Débit |
|---|---|---|---|---|
| 1 | Compilation complète | `make clean && make -j4` | **0,22 s** | — |
| 2 | Simulation headless 100 000 ticks | `./vitsika --headless 100000` | **3,55 s** | 35,5 µs/tick · ~28 000 ticks/s |
| 3 | Simulation headless 1 000 000 ticks (976 jours) | `./vitsika --headless 1000000` | **43,7 s** | 43,7 µs/tick · ~23 000 ticks/s |
| 4 | Suite de tests complète | `make test` | **≈ 50 s** | 1 M ticks + invariants + rig + UI |
| 5 | Capture headless (20 000 ticks + composition 1280×720) | `./tools/shot out.ppm 20000` | **≈ 0,34 s** | — |

## Sortie simulée (1 M ticks, graine de test)

```
headless: 1000000 ticks, stored=2196, deliveries=19322, deaths=5373
```

Détail de la suite (`tests/test_headless`, passe du 24/12/2026 après LOT 0) :

```
ok ant rig: 46 frames x 2 banks, cell 41x25, pivot (20,23), binary alpha, anchored
== Vitsika headless test suite ==
ok world_gen: food=1903 under=1500/70/9/9/12
ok env_tick: regenerated after 240 ticks (total now 856)
ok pheromones: clamp, bounds, evaporation, diffusion
ok iso_camera: 1600 roundtrips (max err 0), camera clamps
   food diffusion: 41 cells reached, 4-fold symmetric
ok diffusion_symmetry: 5 passes, 41 cells reached, 4-fold symmetric
ok climate+flows: seasons/day-night gate foraging, 285 flow tiles consistent
ok digging (parallel): 3 tiles dug, up to 3 workers at once, store capacity 600 -> 750
ok new chamber: 4 tunnel tiles + 7 room tiles dug in 5725 ticks, all connected, housing 70
ok food_drop: noticed after 119 ticks, half home at 2712, emptied at 7784, delivered 200/200
ok lifecycle: castes+roles, old-age death, pupa emergence, nurse feeding, larval starvation, eating, starvation
ok recruitment: deposit rich/poor=19968/2496, near/far=9984/3328, trail left after 120 ticks cold/mild/hot=55856/52648/46841
ok foraging_speed: 300 deliveries in 9026 ticks on average (6 seeds)
   path integration error: rms 36.2/8 tile (4.5 tiles), mean (2.11,0.53)
   loaded speed: 0.87 of unloaded (straight headings)
ok movement: always on grid (worst gap 18 ticks), 0 corner cuts in 580337 diagonal tile changes, speed diag/straight=1.06
ok layers: queen+workers underground, soldiers/foragers on surface, both layers populated
   crowding: 0.0% of 713 ants on tiles holding >= 10 (max 8)
   nest: 44 storage tiles (capacity 2200), 73 room tiles, 144 tiles dug, housing 730
ok sim_1m (976 days): peak=730 alive=714 (w594 s119 q1) brood=16 free_eggs=0 stored=2196 eaten=11154
                     fed_larvae=5972 deliveries=19322 deaths=5373 (starved 13) births=5967 health=90%
ALL TESTS PASSED
ok ui: 436/436 tile centres picked exactly, HUD zones, click-drop (200 units), feeding cursor (6426 px)
```

Conservation vérifiée sur 1 M de ticks :
`livrée = stockée + couvain consommé + mangée + au sol + portée` (écart 0).

Le pic de population vaut exactement le logement creusé : **730 = 73 salles `U_ROOM` × 10**
(avant LOT 0, le logement comptait toutes les cases creusées : pic 1 469).

## Rendu

À 60 FPS affichés (1 tick/frame en vitesse ×1), le tick moyen coûte ~44 µs sur 1 M de ticks,
soit **≈ 2,6 ms de calcul par seconde affichée** : la marge est large pour la composition
logicielle (texture monde pré-rendue 2560×1312, blit du rig, tri en profondeur par comptage).
La composition d'une frame 1280×720 complète (étape 5 ci-dessus, hors ticks) rentre dans
les 0,34 s des 20 000 ticks.

## Réglages mesurés (A/B)

Avant LOT 0 (historique, voir CHANGELOG.md) :

| Expérience | Avant | Après | Gain |
|---|---|---|---|
| Suivi de piste, carte normale (30 k ticks, 8 graines) | 687 livraisons | 878 | **+28 %** |
| Suivi de piste, source unique à 14 cases (12 k ticks, 12 graines) | 234 | 326 | **+39 %** |
| Transport d'un tas de 200 (médiane 10 graines) | 23 776 ticks (sans odeur ni piste) | 5 848 ticks | **÷ 4** |

LOT 0 (24/12/2026, commits focalisés, chacun avec test déterministe) :

| Correction | Mesure avant → après |
|---|---|
| Logement = `U_ROOM` uniquement | pic 1 469 → **730** (= logement creusé) ; livraisons 1 M 36 853 → 19 970 à ce commit |
| Navigation à deux couches + flows reconstruits après excavation | colonie stable sur 1 M de ticks (sans rebuild : effondrement à 30 vivants, famine massive) ; 1 M : pic 660, 655 vivants à ce stade |
| Diffusion du champ nourriture (cadence 1/32 ticks) | 100k ticks : sans diffusion 4 184 livraisons, diffusion pleine 3 861 (−8 %), cadence 32 : **4 454** |
| Fourmis chargées plus lentes | vitesse chargée = **0,87×** à vide (testé) ; 100k ticks : 4 454 → 4 059 livraisons |

Régénérer ces mesures : `make test` (harnais A/B intégré, graines fixes) et
`./vitsika --headless 100000`.
