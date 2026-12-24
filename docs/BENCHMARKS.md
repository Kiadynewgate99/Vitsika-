# Benchmarks — Vitsika (FORMIC)

Mesures **réelles**, exécutées le **24/12/2026** après le LOT 0 (fidélité) et le LOT 1
(caméra libre, nourritures variées, saisons/pluie).
Protocole reproductible : les commandes sont données pour chaque ligne.

## Environnement

| | |
|---|---|
| OS | Linux 7.0.0-48-generic (Ubuntu, x86-64) |
| CPU | Intel Core i5-3210M @ 2,50 GHz (2 cœurs / 4 threads) |
| Assembleur | NASM 3.01 |
| SDL | 2.32.10 (`pkg-config --modversion sdl2`) |
| Compilateur (harnais) | gcc `-O2 -Wall -Wextra -std=c11`, liaison `-no-pie` |
| Binaire `./vitsika` | 1 004 Ko |

## Résultats

| # | Charge | Commande | Temps | Débit |
|---|---|---|---|---|
| 1 | Compilation complète | `make clean && make -j4` | **0,24 s** | — |
| 2 | Simulation headless 100 000 ticks | `./vitsika --headless 100000` | **3,49 s** | 34,9 µs/tick · ~28 600 ticks/s · 3 916 livraisons |
| 3 | Simulation headless 1 000 000 ticks (976 jours) | `./vitsika --headless 1000000` | **52,1 s** | 52,1 µs/tick · ~19 200 ticks/s · 21 670 livraisons |
| 4 | Suite de tests complète | `make test` | **≈ 63 s** | 1 M ticks + invariants + rig + UI |
| 5 | Capture headless (20 000 ticks + composition 1280×720) | `./tools/shot out.ppm 20000` | **≈ 0,34 s** | — |

## Sortie simulée (1 M ticks, graine de test)

```
headless: 1000000 ticks, stored=1857, deliveries=21670, deaths=6171
```

Détail de la suite (`tests/test_headless`, passe du 24/12/2026 après LOT 1) :

```
ok ant rig: 46 frames x 2 banks, cell 41x25, pivot (20,23), binary alpha, anchored
== Vitsika headless test suite ==
ok world_gen: food=541 under=1500/70/9/9/12
ok spawn_food_cluster: range 50..119, clamp reached 110 cells
ok env_tick: regenerated after 240 ticks (total now 369)
ok calendar: continuous day counter, 30-day seasons, no year wrap in helpers
ok food_types: seeds/insect/carcass/fruit ranges, kind quality + collect times
ok pheromones: clamp, bounds, evaporation, diffusion
ok iso_camera: 1600 roundtrips (max err 0), camera clamps
   food diffusion: 41 cells reached, 4-fold symmetric
ok diffusion_symmetry: 5 passes, 41 cells reached, 4-fold symmetric
ok climate+flows: seasons/day-night gate foraging, 249 flow tiles consistent
ok weather+rot: rain cools/blocks/washes out, rot by kind, pile immune, frozen kept (wash 0.70x)
ok digging (parallel): 3 tiles dug, up to 3 workers at once, store capacity 600 -> 750
ok new chamber: 5 tunnel tiles + 7 room tiles dug in 6883 ticks, all connected, housing 70
ok food_drop: noticed after 124 ticks, half home at 1925, emptied at 5712, delivered 200/200
ok lifecycle: castes+roles, old-age death, pupa emergence, nurse feeding, larval starvation, eating, starvation
ok recruitment: deposit rich/poor=19968/2496, near/far=9984/3328, trail left after 120 ticks cold/mild/hot=55856/52648/46841
ok foraging_speed: 300 deliveries in 14102 ticks on average (6 seeds)
   path integration error: rms 35.0/8 tile (4.4 tiles), mean (-1.13,-1.32)
   loaded speed: 0.87 of unloaded (straight headings)
ok movement: always on grid (worst gap 18 ticks), 0 corner cuts in 667394 diagonal tile changes, speed diag/straight=1.06
ok layers: queen+workers underground, soldiers/foragers on surface, both layers populated
   crowding: 4.7% of 859 ants on tiles holding >= 10 (max 10)
   nest: 37 storage tiles (capacity 1850), 87 room tiles, 152 tiles dug, housing 870
ok sim_1m (976 days): peak=870 alive=860 (w713 s146 q1) brood=10 free_eggs=0 stored=1857 eaten=12898
                     fed_larvae=6915 deliveries=21670 deaths=6171 (starved 5) births=6911 health=94%
ALL TESTS PASSED
ok ui: 438/438 tile centres picked exactly, HUD zones, click-drop (200 units), feeding cursor (6426 px)
```

Conservation vérifiée sur 1 M de ticks (y compris la nourriture gâtée) :
`stockée + dépensée + mangée + gâtée + au sol + portée` ne décroît jamais (les sources
naturelles ajoutent de la nourriture au système).

Le pic de population vaut exactement le logement creusé : **870 = 87 salles `U_ROOM` × 10**.

## Rendu

À 60 FPS affichés (1 tick/frame en vitesse ×1), le tick moyen coûte ~52 µs sur 1 M de ticks,
soit **≈ 3,1 ms de calcul par seconde affichée** : la marge est large pour la composition
logicielle (texture monde pré-rendue 2560×1368, blit du rig, tri en profondeur par comptage).
La composition d'une frame 1280×720 complète (étape 5 ci-dessus, hors ticks) rentre dans
les 0,34 s des 20 000 ticks. La pluie (jusqu'à 192 traits/frame) est couverte par le check UI.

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

LOT 1 (24/12/2026, même branche `feat/lot1-calendar-weather`) :

| Fonctionnalité | Mesure |
|---|---|
| Calendrier jour par jour | `Jour N` continu ; helpers `calendar_day/season_index/day_in_season` testés aux bornes (jour 30/31, 90/91, 120/121) |
| Caméra libre | drag souris + clic minicarte (`minimap_focus`) testés dans `ui_check` ; flèches inchangées |
| Nourritures variées + pourriture | graines 50..119/q3/6 ticks, insecte 15..35/q6/8, carcasse 80..140/q8/12, fruit 30..60/q5/8 (quantités et qualités testées au ramassage) ; pourriture par type, pile joueur immunisée, `food_spoiled` dans la conservation |
| Pluie complète | −4 °C et fourrage bloqué pendant la fenêtre de pluie (testé) ; piste restante après 120 ticks = **0,70×** celle à sec (testé) ; rendu de pluie vérifié au pixel dans `ui_check` |
| Effet net 1 M | pic 730 → **870**, livraisons 19 322 → **21 670**, naissances 5 967 → 6 911, morts de faim 13 → **5** ; 100k ticks : 4 059 → 3 916 livraisons (pluie + collecte plus lente), vitesse de fourrage 300 livraisons en 9 026 → 14 102 ticks en moyenne |

Régénérer ces mesures : `make test` (harnais A/B intégré, graines fixes) et
`./vitsika --headless 100000`.
