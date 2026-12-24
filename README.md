# 🐜 Vitsika — FORMIC

**Simulation de colonie de fourmis en assembleur x86-64 (NASM) + SDL2, vue isométrique.**

Les fourmis cherchent la nourriture, la ramènent au nid en suivant les phéromones, creusent de nouvelles
chambres, nourrissent le couvain et font grandir la colonie — jusqu'à ~1 400 individus sur 976 jours
simulés. Tout le moteur (biologie, phéromones, creusement, rendu logiciel, HUD) est écrit en assembleur,
sans moteur de jeu ni couche d'abstraction.

![Surface](docs/screenshot-surface.png)

[![Release](https://img.shields.io/github/v/release/Kiadynewgate99/Vitsika-?color=2ea44f)](https://github.com/Kiadynewgate99/Vitsika-/releases)
[![Build & tests](https://img.shields.io/github/actions/workflow/status/Kiadynewgate99/Vitsika-/build.yml?branch=master&label=build%20%26%20tests)](https://github.com/Kiadynewgate99/Vitsika-/actions)
[![Tag](https://img.shields.io/github/v/tag/Kiadynewgate99/Vitsika-?sort=semver)](https://github.com/Kiadynewgate99/Vitsika-/tags)
[![Platform](https://img.shields.io/badge/platform-Linux%20x86--64-lightgrey)](#prérequis)
[![NASM](https://img.shields.io/badge/NASM-3.x-30299f)](#prérequis)
[![SDL2](https://img.shields.io/badge/SDL2-2.32-strongblue)](#prérequis)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Code](https://img.shields.io/badge/code-~11k%20lines-blue)](#architecture)
[![Last commit](https://img.shields.io/github/last-commit/Kiadynewgate99/Vitsika-)](https://github.com/Kiadynewgate99/Vitsika-/commits)

- [Aperçu](#aperçu) · [Fonctionnalités](#fonctionnalités) · [Prérequis](#prérequis) · [Compilation](#compilation)
- [Lancement](#lancement) · [Contrôles](#contrôles) · [Architecture](#architecture) · [Tests](#tests)
- [Benchmarks](#benchmarks) · [Releases & tags](#releases--tags) · [Roadmap](#roadmap) · [Contribution](#contribution)

---

## Aperçu

| Surface | Phéromones |
|---|---|
| ![Surface](docs/screenshot-surface.png) | ![Phéromones](docs/screenshot-pheromones.png) |
| **Souterrain** | **Rig des fourmis (46 frames × 2 banques)** |
| ![Souterrain](docs/screenshot-underground.png) | ![Rig](docs/ant_rig_preview.png) |

Captures générées sans fenêtre via `make tools/shot` (moteur réel, 20 000 ticks).
Décor procédural : ![Décor](docs/decor_preview.png)

## Fonctionnalités

**Biologie & simulation**
- Castes : **reine** (pondeuse, immobile dans sa chambre), **ouvrières**, **soldats** (patrouille du nid) ;
  tâches réparties par âge (nourrices, fouilleuses, butineuses).
- Cycle complet : œuf → larve nourrie par les nourrices → nymphe → adulte ; faim individuelle, métabolisme
  et vieillissement ralentis au froid, mort de faim, durée de vie aléatoire par fourmi.
- Climat : saison + heure du jour → température ; la ponte s'arrête sous 12 °C, la colonie survit à l'hiver.
- Orientation par intégration de trajet avec erreur d'odomètre (on ne connaît plus la position du nid),
  reconnaissance du nid à 3 cases, champs de flux (BFS) pour circuler dans le nid.
- Phéromones nourriture/nid en virgule fixe, double tampon (diffusion symétrique 4 axes vérifiée par test),
  recrutement mesuré : dépôt proportionnel à la qualité et décroissant avec la distance (+28 % de
  livraisons sur la carte normale, +39 % avec une source unique éloignée, A/B 8–12 graines).

**Colonie vivante**
- Population réelle : pic **1 469**, stabilisation ~**1 372** individus après 976 jours
  (limite = fécondité de la reine × durée de vie). `MAX_ANTS` (8 192) n'est qu'une borne technique.
- **Creusement** : si le stock (50/case) ou le couvain (7/case) déborde, un ouvrier oïsif creuse une
  nouvelle case (file de chantiers, 4 ouvriers en parallèle, chantier repris si le creuseur meurt) ;
  nouvelles chambres reliées par galeries, pièces d'habitation (10 fourmis/case).
- Anti-congestion : compteur d'occupation par case, choix pondéré `K/(K+occ)` —
  fourmis sur des cases à ≥ 10 individus : **59 % → 1,6 %**.
- **Nourrir** : déposez une pile de 200 unités d'un clic, suivez son retour au nid en direct
  (repérée → moitié rentrée → vidée, ex. 200/200 livrées en 6 528 ticks).

**Rendu & interface**
- Vue isométrique en bloc de terre : relief par champ de hauteurs, parois stratifiées, terrain texturé
  par pixel en coordonnées monde, décor généré (monticule, rochers, buissons, fleurs), ombres portées.
- Vue souterraine en relief : terre pleine + galeries/chambres creusées, reine couronnée visible.
- Rig pixel-art : 46 frames nettoyées × 2 banques (ouvrière sombre / soldat rouge), animations
  repos / marche / course / portage / fouille / mort (cadavre 600 ticks), phase propre à chaque fourmi.
- HUD complet : date et météo, réserve, panneau Colonie (population par caste, santé), journal
  d'événements, minicarte avec cadre caméra, barre d'outils (Nourrir, Détruire*, Chemins, Surface/Souterrain, Statistiques).

*\* boutons « construire / détruire / améliorer » grisés : voir [Roadmap](#roadmap).*

## Prérequis

- Linux x86-64 (Ubuntu/Debian testé)
- `nasm` (3.x), `gcc`, `make`
- `libsdl2-dev` (+ `pkg-config` pour la détection automatique)
- `python3`, `python3-numpy`, `python3-pil`, `python3-scipy` — uniquement pour régénérer les assets (`tools/gen_*.py`) ; les fichiers générés sont versionnés dans `assets/` et le build ne les régénère pas sur un clone frais

```sh
sudo apt install build-essential nasm libsdl2-dev pkg-config python3 python3-numpy python3-pil python3-scipy
```

## Compilation

```sh
make            # produit ./vitsika
make test       # harnais headless (1 000 000 de ticks) + rig + UI — ~80 s
make run        # lance le jeu
make tools/shot # capture PPM headless : ./tools/shot out.ppm [ticks] [souterrain] [phéromones]
make clean
```

Sans `pkg-config`, la liaison utilise `-lSDL2`. Surcharge possible :

```sh
make NASM=/chemin/vers/nasm SDL_LIBS="-L/chemin -lSDL2"
```

## Lancement

```sh
./vitsika                   # fenêtre SDL2 1280×720
./vitsika --headless 50000  # N ticks sans fenêtre, compteurs affichés
```

## Contrôles

| Entrée | Action |
|---|---|
| `Échap` | Quitter |
| `Espace` / `⏸` | Pause / reprise |
| `▶ SPEED` | Vitesse ×1 → ×2 → ×4 |
| `PHERO` | Afficher/masquer les phéromones (nourriture/nid) |
| `Tab` / `Souterrain` | Couche surface / souterraine |
| Flèches / glisser | Déplacer la caméra |
| `Nourrir` + clic | Déposer 200 unités de nourriture (clic droit pour quitter l'outil) |
| `RESET` | Nouvelle partie (même graine, compteurs à zéro) |

## Architecture

```
main.asm                    données partagées (.bss/.data), boucle SDL2, input, UI
include/                    constants.inc, structures.inc, macros.inc
engine/random.asm           PRNG xorshift32
engine/pheromone.asm        champs phéromones (nourriture / nid), diffusion double tampon
engine/environment.asm      génération du monde, nourriture, souterrain
engine/colony.asm           climat, couvain, creusement, journal d'événements
engine/food.asm             nourriture déposée par le joueur, transport organisé
engine/ant.asm              comportement des fourmis, tick de simulation
rendering/isometric.asm     conversions grille <-> écran isométrique
rendering/camera.asm        caméra (centrage, panoramique, bornes)
rendering/sprites.asm       blit du rig, tri en profondeur
rendering/render.asm        rendu logiciel (terrain en relief) + présentation SDL2
rendering/hud.asm           barre d'outils, panneaux, minicarte, journal
assets/ + tools/gen_*.py    génération procédurale (rig, terrain, décor, police)
tests/headless.c            harnais de test C (1 M ticks, invariants, A/B)
tests/check_rig.py          validation du rig (46 frames × 2 banques)
docs/                       captures d'écran, benchmarks
```

**Conventions** — System V AMD64, pile alignée 16 octets avant chaque `call` ;
liaison non-PIE (`gcc -no-pie`) ; monde 40×40, texel iso 64×32, texture 2560×1312 ;
fenêtre 1280×720 = vue 960×672 + panneau 320 px + barre basse 48 px ;
phéromones `uint16` virgule fixe (échelle 64), évaporation/diffusion réglées par mesure A/B.

## Tests

`make test` vérifie (sortie réelle, graine fixe) :

- génération du monde, `spawn_food_cluster` (50..119, saturation 255), régénération `env_tick` ;
- phéromones : bornes, évaporation, diffusion **symétrique 4 axes** ;
- conversions isométriques sur les 1 600 cases (erreur max 0), bornes caméra ;
- climat/saisons, champs de flux BFS (4 455 tuiles cohérentes), creusement parallèle
  (3 tuiles, 3 ouvriers), nouvelle chambre connectée, dépôt de nourriture (200/200) ;
- cycle de vie complet (castes, famine larvaire, nourrices) et recrutement A/B ;
- **1 000 000 de ticks (976 jours)** : pic 1 469 · livraisons 36 853 · naissances 11 503 ·
  conservation exacte de la nourriture ; rig 46×2 et UI (436/436 centres de tuiles).

Détail complet : [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) · Historique des réglages : [`CHANGELOG.md`](CHANGELOG.md) · Plan : [`PLAN.md`](PLAN.md)

## Benchmarks

Mesurés le 24/12/2026 sur Intel Core i5-3210M @ 2,50 GHz (4 cœurs), NASM 3.01, SDL2 2.32 :

| Charge | Résultat |
|---|---|
| Compilation complète (`make clean && make -j4`) | **≈ 0,23 s** |
| Headless 100 000 ticks (~343 fourmis) | **4,9 s** — 48 µs/tick · ~20 600 ticks/s |
| Headless 1 000 000 ticks (976 jours, ~1 370 fourmis) | **75,2 s** — 75 µs/tick · ~13 300 ticks/s |
| `make test` (1 M ticks + suite complète) | **≈ 83 s** |
| Capture headless 20 000 ticks + 1 frame | **≈ 0,4 s** |
| Binaire | **995 Ko** |

La colonie tient 60 FPS en rendu : le tick coûte ~75 µs même à 1 400 fourmis
(≈ 4,5 ms/s de simulation à 60 ticks/s affichés). Protocole et résultats détaillés :
[`docs/BENCHMARKS.md`](docs/BENCHMARKS.md).

## Releases & tags

| Tag | Contenu |
|---|---|
| [`v2.0.0`](https://github.com/Kiadynewgate99/Vitsika-/releases/tag/v2.0.0) | README pro, benchmarks, CI, captures fraîches — version courante |
| [`v1.3.0`](https://github.com/Kiadynewgate99/Vitsika-/releases/tag/v1.3.0) | Tests/benchmarks : harnais 1 M ticks, rig, UI, A/B recrutement |
| [`v1.2.0`](https://github.com/Kiadynewgate99/Vitsika-/releases/tag/v1.2.0) | Rendu & HUD : relief, souterrain, rig animé, minicarte |
| [`v1.1.0`](https://github.com/Kiadynewgate99/Vitsika-/releases/tag/v1.1.0) | Moteur colonie : castes, climat, creusement, cycle larvaire |
| [`v1.0.0`](https://github.com/Kiadynewgate99/Vitsika-/releases/tag/v1.0.0) | Socle compilable : boucle SDL2, UI de base, reproduction |

## Roadmap

- **R3** Nécrophorie : transport des cadavres vers un dépotoir, hygiène du nid
- **R4** Prédateurs : araignée/fourmilion, phéromone d'alarme, défense par les soldats
- **R6** Météo : pluie, humidité, canicule · **R7** Colonies rivales et raids
- Vue en coupe (terrain + souterrain dans le même bloc), construire/détruire/améliorer
- Lumière dynamique jour/nuit, saisons teintées, zoom caméra ×2

## Contribution

```sh
git clone https://github.com/Kiadynewgate99/Vitsika-.git && cd Vitsika-
make test        # tout doit rester vert, y compris les 1 M de ticks
```

1. Créez une branche `feat/…` ou `fix/…` depuis `master`.
2. NASM x86-64, convention System V, `rsp % 16 == 0` avant chaque `call`, liaison `-no-pie`.
3. Ouvrez une PR : build + `make test` doivent passer (CI incluse).

## Licence

MIT — voir [`LICENSE`](LICENSE).
