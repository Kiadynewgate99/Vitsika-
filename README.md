# Vitsika (FORMIC)

Simulation de colonie de fourmis en vue isométrique, écrite en assembleur
x86-64 (NASM) avec SDL2 pour l'affichage.

Les fourmis cherchent la nourriture, la ramènent au nid en suivant les
phéromones, et le monde évolue (sources de nourriture, galeries et chambres
souterraines). La colonie dépense sa nourriture stockée pour élever de
nouvelles fourmis (jusqu'à 250). L'interface affiche le monde, les
statistiques et permet de mettre en pause, changer la vitesse, afficher les
phéromones, basculer la couche souterraine et réinitialiser la partie.

## Prérequis

- Linux x86-64 (Ubuntu/Debian testé)
- `nasm` (3.x)
- `gcc`, `make`
- `libsdl2-dev` (et `pkg-config` pour la détection automatique)

```sh
sudo apt install build-essential nasm libsdl2-dev pkg-config
```

## Construction

```sh
make          # produit ./vitsika
make test     # harnais headless (1 000 000 de ticks + tests unitaires)
make run      # lance le jeu
make clean    # nettoie les objets et binaires
```

Si `pkg-config` n'est pas disponible, la liaison utilise `-lSDL2`. Il est
possible de surcharger la détection :

```sh
make NASM=/chemin/vers/nasm SDL_LIBS="-L/chemin -lSDL2"
```

## Lancement

```sh
./vitsika                  # fenêtre SDL2 1280x720
./vitsika --headless 50000 # exécute N ticks sans fenêtre et affiche les compteurs
```

## Contrôles

| Entrée | Action |
|---|---|
| `Échap` | Quitter |
| `Espace` / bouton `PAUSE` | Pause / reprise |
| Bouton `SPEED` | Vitesse ×1 → ×2 → ×4 |
| Bouton `PHERO` | Afficher/masquer les phéromones (nourriture/nid) |
| `Tab` / bouton `LAYER` | Couche surface / souterraine |
| Flèches | Déplacer la caméra |
| Bouton `RESET` | Nouvelle partie (même graine, compteurs remis à zéro) |
| Clic gauche sur les boutons | Déclenche l'action du bouton |

## Aperçu

![Surface](docs/screenshot-surface.png)
![Phéromones](docs/screenshot-pheromones.png)
![Souterrain](docs/screenshot-underground.png)

## Architecture

```
main.asm                    données partagées (.bss/.data), boucle SDL2, input, UI
include/                    constants.inc, structures.inc, macros.inc
engine/random.asm           PRNG xorshift32
engine/pheromone.asm        champs phéromones (nourriture / nid)
engine/environment.asm      génération du monde, nourriture, souterrain
engine/ant.asm              comportement des fourmis, tick de simulation
rendering/isometric.asm     conversions grille <-> écran isométrique
rendering/camera.asm        caméra (centrage, panoramique, bornes)
rendering/render.asm        rendu logiciel + présentation SDL2
tests/headless.c            harnais de test C
tests/wrappers.asm          adaptateurs C pour retours multi-registres
docs/                       captures d'écran
```

### Format et conventions

- Convention d'appel System V AMD64, pile alignée sur 16 octets avant chaque
  appel (`rsp % 16 == 0`).
- Liaison non PIE (`gcc -no-pie`) pour conserver l'adressage des symboles.
- Monde : grille 40×40, texel logique isométrique 64×32, texture du monde
  2560×1312 ; vue 960×672 + panneau latéral 320 px + barre basse 48 px.
- Phéromones : champs `uint16` en virgule fixe (échelle 64, max 65535),
  dépôts logiques 10 (nid) / 26 (nourriture), évaporation 127/128 par tick,
  diffusion tous les 8 ticks.

## Tests

`make test` vérifie :

- génération du monde (nid, nourriture, chambres souterraines) ;
- `spawn_food_cluster` : quantités 50..119 et saturation à 255 ;
- `env_tick` : régénération d'une source après épuisement ;
- phéromones : bornes, évaporation, diffusion ;
- conversions isométriques sur les 1 600 cases et bornes caméra ;
- 1 000 000 de ticks de simulation avec canaris de mémoire, conservation de
  la nourriture (stockée + dépensée + au sol + portée), cohérence des
  compteurs, naissances (coût `REPRO_COST` = 24) et validité des fourmis.
