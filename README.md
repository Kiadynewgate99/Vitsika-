# 🐜 Vitsika — FORMIC

**Simulation de colonie de fourmis en assembleur x86-64 (NASM) + SDL2, vue isométrique.**

Les fourmis cherchent la nourriture, la ramènent au nid en suivant les phéromones, creusent de nouvelles
chambres, nourrissent le couvain et font grandir la colonie — pic mesuré **730 individus** sur 976 jours
simulés, plafonnés par les salles d'habitation réellement creusées (10 fourmis/case `U_ROOM`).
Tout le moteur (biologie, phéromones, navigation surface/souterrain, rendu logiciel, HUD) est écrit en
assembleur, sans moteur de jeu ni couche d'abstraction.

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
- **Navigation à deux couches** : chaque fourmi a une couche (surface ou souterraine) ; déplacements,
  collisions et champs BFS respectent la couche — on ne circule dans le nid que dans les galeries creusées.
- Phéromones nourriture/nid en virgule fixe, **les deux champs diffusent** par double tampon symétrique
  4 axes (vérifié par test ; le champ nourriture diffuse lentement, tous les 32 ticks, pour rester une
  piste), recrutement mesuré : dépôt proportionnel à la qualité et décroissant avec la distance
  (+28 % de livraisons sur la carte normale, +39 % avec une source unique éloignée, A/B 8–12 graines).
- Une fourmi chargée marche à **0,87×** la vitesse d'une fourmi à vide (mesuré par le test de mouvement).

**Colonie vivante**
- Population réelle : pic **730**, stabilisation ~**714** individus après 976 jours. La limite est le
  logement — seules les salles d'habitation `U_ROOM` creusées hébergent (10/case ; tunnels et stockage = 0) —
  puis la fécondité de la reine. `MAX_ANTS` (8 192) n'est qu'une borne technique.
- **Creusement** : si le stock (50/case) ou le couvain (7/case) déborde, un ouvrier oïsif creuse une
  nouvelle case (file de chantiers, 4 ouvriers en parallèle, chantier repris si le creuseur meurt) ;
  nouvelles chambres reliées par galeries, pièces d'habitation (10 fourmis/case).
- Anti-congestion : compteur d'occupation par case, choix pondéré `K/(K+occ)` —
  fourmis sur des cases à ≥ 10 individus : **0,0 %** (max 8/case à 713 fourmis, test 1 M).
- **Nourrir** : déposez une pile de 200 unités d'un clic, suivez son retour au nid en direct
  (repérée → moitié rentrée → vidée, ex. 200/200 livrées, vidée en 7 784 ticks au test).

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
- climat/saisons, champs de flux BFS souterrains et de surface, navigation par couche
  (reine et ouvrières sous terre, soldats et fourragères en surface), creusement parallèle
  (3 tuiles, 3 ouvriers), nouvelle chambre connectée et atteignable dans les flows,
  dépôt de nourriture (200/200, statistiques par dépôt), événements décès/famine au journal ;
- cycle de vie complet (castes, famine larvaire, nourrices) et recrutement A/B ;
- **1 000 000 de ticks (976 jours)** : pic 730 (= 73 salles × 10) · livraisons 19 322 · naissances 5 967 ·
  conservation exacte de la nourriture ; rig 46×2 et UI (436/436 centres de tuiles).

Détail complet : [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) · Historique des réglages : [`CHANGELOG.md`](CHANGELOG.md) · Plan : [`PLAN.md`](PLAN.md)

## Benchmarks

Mesurés le 24/12/2026 sur Intel Core i5-3210M @ 2,50 GHz (4 cœurs), NASM 3.01, SDL2 2.32 :

| Charge | Résultat |
|---|---|
| Compilation complète (`make clean && make -j4`) | **≈ 0,22 s** |
| Headless 100 000 ticks | **3,5 s** — 35 µs/tick · ~28 000 ticks/s |
| Headless 1 000 000 ticks (976 jours, pic 730 fourmis) | **43,7 s** — 44 µs/tick · ~23 000 ticks/s |
| `make test` (1 M ticks + suite complète) | **≈ 50 s** |
| Capture headless 20 000 ticks + 1 frame | **≈ 0,34 s** |
| Binaire | **997 Ko** |

La colonie tient 60 FPS en rendu : le tick coûte ~44 µs en moyenne même au pic de population
(≈ 2,6 ms/s de simulation à 60 ticks/s affichés). Protocole et résultats détaillés :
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
