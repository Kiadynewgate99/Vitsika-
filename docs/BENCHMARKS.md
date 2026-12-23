# Benchmarks — Vitsika (FORMIC)

Mesures **réelles**, exécutées le **24/12/2026** (une seule passe, machine ci-dessous).
Protocole reproductible : les commandes sont données pour chaque ligne.

## Environnement

| | |
|---|---|
| OS | Linux 7.0.0-48-generic (Ubuntu, x86-64) |
| CPU | Intel Core i5-3210M @ 2,50 GHz (2 cœurs / 4 threads) |
| Assembleur | NASM 3.01 |
| SDL | 2.32.10 (`pkg-config --modversion sdl2`) |
| Compilateur (harnais) | gcc `-O2 -Wall -Wextra -std=c11`, liaison `-no-pie` |
| Binaire `./vitsika` | 995 Ko |

## Résultats

| # | Charge | Commande | Temps | Débit |
|---|---|---|---|---|
| 1 | Compilation complète | `make clean && make -j4` | **0,23 s** | — |
| 2 | Simulation headless 100 000 ticks | `./vitsika --headless 100000` | **4,85 s** | 48,5 µs/tick · ~20 600 ticks/s |
| 3 | Simulation headless 1 000 000 ticks (976 jours) | `./vitsika --headless 1000000` | **75,2 s** | 75,2 µs/tick · ~13 300 ticks/s |
| 4 | Suite de tests complète | `make test` | **82,6 s** | 1 M ticks + invariants + rig + UI |
| 5 | Capture headless (20 000 ticks + composition 1280×720) | `./tools/shot out.ppm 20000` | **≈ 0,39 s** | — |

Le coût/tick croît avec la population (4,9 µs/tick à ~120 fourmis → 75 µs/tick à ~1 370) :
c'est le comportement attendu d'une simulation O(population) par tick.

## Sortie simulée (1 M ticks, graine de test)

```
headless: 1000000 ticks, stored=2547, deliveries=36853, deaths=10251
```

Détail de la suite (`tests/test_headless`, extraits de la passe du 24/12/2026) :

```
ok world_gen: food=1903 under=1500/70/9/9/12
ok env_tick: regenerated after 240 ticks (total now 856)
ok pheromones: clamp, bounds, evaporation, diffusion
ok iso_camera: 1600 roundtrips (max err 0), camera clamps
ok diffusion_symmetry: 5 passes, 41 cells reached, 4-fold symmetric
ok climate+flows: seasons/day-night gate foraging, 4455 flow tiles consistent
ok digging (parallel): 3 tiles dug, up to 3 workers at once, store capacity 600 -> 750
ok new chamber: 4 tunnel tiles + 7 room tiles dug in 5750 ticks, all connected, housing 970
ok food_drop: noticed after 71 ticks, half home at 3471, emptied at 6528, delivered 200/200
ok sim_1m (976 days): peak=1469 alive=1372 (w1140 s231 q1) brood=20 stored=2547
                     eaten=22794 fed_larvae=11512 deliveries=36853 deaths=10251 (starved 9)
                     births=11503 health=93%
ok ui: 436/436 tile centres picked exactly, HUD zones, click-drop (200 units), feeding cursor (6426 px)
ok ant rig: 46 frames x 2 banks, cell 41x25, pivot (20,23), binary alpha, anchored
ALL TESTS PASSED
```

Conservation vérifiée sur 1 M de ticks :
`livrée = stockée + couvain consommé + mangée + au sol + portée` (écart 0).

## Rendu

À 60 FPS affichés (1 tick/frame en vitesse ×1), le tick de 1 400 fourmis coûte
~75 µs, soit **< 5 ms de calcul par seconde affichée** : la marge est large pour
la composition logicielle (texture monde pré-rendue 2560×1312, blit du rig,
tri en profondeur par comptage). La composition d'une frame 1280×720 complète
(étape 5 ci-dessus, hors ticks) rentre dans les 0,39 s des 20 000 ticks.

## Réglages mesurés (A/B, voir CHANGELOG.md)

| Expérience | Avant | Après | Gain |
|---|---|---|---|
| Suivi de piste, carte normale (30 k ticks, 8 graines) | 687 livraisons | 878 | **+28 %** |
| Suivi de piste, source unique à 14 cases (12 k ticks, 12 graines) | 234 | 326 | **+39 %** |
| Transport d'un tas de 200 (médiane 10 graines) | 23 776 ticks (sans odeur ni piste) | 5 848 ticks | **÷ 4** |
| Congestion (part des fourmis sur cases ≥ 10) | 59 % | 1,6 % | — |

Régénérer ces mesures : `make test` (harnais A/B intégré, graines fixes).
