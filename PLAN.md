# Vitsika (FORMIC) — Plan d'exécution et de terminaison

Simulation de colonie de fourmis en vue isométrique — x86-64 NASM + SDL2.

Dernière mise à jour : 2026-12-17

---

## 1. État des lieux après corrections

### 1.1 Ce qui fonctionne

- Les 6 modules s'assemblent sans erreur avec `nasm -f elf64` (NASM 3.01).
- Le moteur a été validé par un harnais de test C temporaire (non versionné) :
  - `gen_world()` : nid (20,20), ~1900 unités de nourriture, souterrain
    {1500 roche, 70 tunnel, 9 reine, 9 couvain, 12 stockage} ;
  - `init_colony()` : 120 fourmis ;
  - 100 000 ticks sans crash, 493 livraisons, compteurs cohérents.

### 1.2 Bugs corrigés le 2026-12-17

| # | Fichier / fonction | Bug | Correction |
|---|---|---|---|
| 1 | `environment.asm` `gen_underground` | `rep stosb` sans charger `rdi` : 1600 octets effacés à une adresse résiduelle | `mov rdi, rbx` avant `rep stosb` |
| 2 | `environment.asm` `carve_chamber` | `TILE_IDX rax, rax, rdx` auto-écrasait `rax` ; `lea rcx,[under_tiles]` écrasait `ecx` (hauteur de boucle) → boucle quasi infinie + écritures hors tableau | index dans `r11`, hauteur dans `r10d` |
| 3 | `environment.asm` `carve_path_from_nest` | `TILE_IDX rax, …, rax` réutilisait l'index comme coordonnée → écritures hors tableau (ex. 32819) | coordonnée `y` dans `r8d`, index dans `rax` |
| 4 | `environment.asm` `gen_underground` | chemins gravés après les chambres → écrasaient `U_QUEEN`/`U_BROOD`/`U_STORAGE` | chemins dessinés d'abord |
| 5 | `environment.asm` `spawn_food_cluster` | `TILE_IDX` écrasait `eax` (quantité) → `add [rcx+rax], al` ajoutait l'index | quantité dans `r10d`, addition bornée à 255 |
| 6 | `pheromone.asm` `diffuse_field` | `mov eax, r14` / `mov ecx, r13` invalides en 64 bits (le module ne s'assemblait pas) | `mov eax, r14d` / `mov ecx, r13d` (×4) |
| 7 | ABI pile 16 octets | `ant_step` (sub 8), `choose_dir` (sub 40 + push autour des appels), `env_tick` (aucun ajustement), `gen_underground` (sub 40) | `ant_step` sans sub ; `choose_dir` sub 48 sans push/pop (cand_weight préserve `rbx`) ; `env_tick` sub 8 ; `gen_underground` sub 32 |
| 8 | `environment.asm` `gen_world` | `mov edi, r12` tronquait l'adresse de `food_qty` à 32 bits | `lea rdi, [food_qty]` |
| 9 | `rendering/isometric.asm` `screen_to_tile` | ne retirait pas l'origine `ISO_OX`/`ISO_OY` | soustraction ajoutée au contrat |
| 10 | divers | ligne morte `phero_clear`, redondances `cam_center_nest` | nettoyé |

### 1.3 Points ouverts initiaux (résolus en phases 1, 3 et 4)

- **Perte de nourriture transportée** : résolu en phase 1. Une fourmi recyclée
  à `MAX_AGE` rend son unité dans `food_qty` sur sa case courante (plafonnée
  à 255).
- **Équilibrage** : résolu en phase 4. Biais de retour au nid (gradient de
  Manhattan ×60), phéromones en virgule fixe et régénération `env_tick` :
  sur 1 M ticks, `stored=5291`, `deliveries=5291`, états `113/0/6/1`.
- La colonie démarre à 120 fourmis et peut croître jusqu'à `MAX_ANTS` (250) :
  chaque naissance coûte `REPRO_COST` (24) unités de nourriture stockée,
  suivies par `food_spent`/`ants_born`.
- Le harnais de test est intégré (`tests/headless.c`, cible `make test`).
- Le bouton gauche utilisait un mauvais offset d'événement SDL (dword au lieu
  d'octet) : corrigé et validé par injection d'événements X11.

---

## 2. Architecture cible et conventions

### 2.1 Découpage des modules

```
include/    constants.inc, structures.inc, macros.inc
engine/     random.asm, pheromone.asm, environment.asm, ant.asm
rendering/  isometric.asm, camera.asm
main.asm    NOUVEAU — données (.bss/.data), boucle SDL2, input, rendu, UI
```

### 2.2 Symboles à définir dans `main.asm`

| Symbole | Type | Taille |
|---|---|---|
| `ants` | `resb ANT_size*MAX_ANTS` | 12 000 o (48 × 250) |
| `ant_count` | `resd 1` | 4 |
| `terrain`, `food_qty`, `under_tiles` | `resb GRID_CELLS` | 1 600 o chacun |
| `phero_food`, `phero_nest` | `resw GRID_CELLS` | 3 200 o chacun |
| `rng_state`, `nest_tx`, `nest_ty` | `resd 1` | 4 chacun |
| `food_stored`, `deliveries`, `ant_deaths`, `food_spent`, `ants_born`, `sim_ticks` | `resd 1` | 4 chacun |
| `cam_x`, `cam_y` | `resd 1` | 4 chacun |
| `rng_seed`, `init_colony`, `gen_world`, `sim_tick_all` | points d'entrée moteur | — |
| `iso_tile_center`, `iso_fixed_to_screen`, `screen_to_tile`, `cam_center_nest`, `cam_pan` | points d'entrée rendu | — |

### 2.3 Conventions à respecter partout

- **SysV AMD64** : args dans `edi, esi, edx, ecx, r8d, r9d` ; retour `eax`/`edx` ;
  `rbx, rbp, r12–r15` préservés ; **`rsp % 16 == 0` avant chaque `call`**
  (à l'entrée d'une fonction `rsp % 16 == 8`, donc un nombre pair de pushes ⇒
  ajouter un `sub rsp, 8`, un nombre impair ⇒ rien à ajouter).
- `default rel` partout, liaison **non PIE** (`gcc -no-pie`) pour garder les
  adresses 32 bits ; ne jamais utiliser `mov edi, <symbole>`.
- `TILE_IDX dest, tx, ty` fait `mov dest, ty; imul dest, GRID_W; add dest, tx` :
  **`dest` doit être différent de `ty`** (et de `tx` de préférence), et ne pas
  compter sur `eax` après l'avoir utilisé comme opérande.
- Lier avec `gcc -no-pie` et un `main` (en asm) pour laisser la libc s'initialiser
  (SDL2 en a besoin) ; appels aux fonctions SDL via PLT : `call SDL_Init wrt ..plt`.
- Convention d'affichage déduite des constantes :
  fenêtre 1280×720 = vue 960×672 + panneau latéral droit 320 px + barre basse
  48 px ; la caméra cadre la texture du monde (2560×1312) dans la vue 960×672.

---

## 3. Feuille de route

### Phase 0 — Socle compilable (1/2 journée)

**Objectif** : un binaire `vitsika` qui démarre.

- [x] `main.asm` : `section .bss`/`.data` (tous les symboles §2.2), `main(edi,esi)` :
      `rng_seed`, `gen_world`, `init_colony`, `cam_center_nest`, boucle minimale
      (ex. mode headless : N ticks puis sortie, ou fenêtre SDL vide).
- [x] `Makefile` : `nasm -f elf64 -I include`, liaison `gcc -no-pie`,
      cible `make test` (harnais C) et `make clean` ; détection de `nasm` et
      de `pkg-config sdl2`.
- [x] `README.md` (prérequis, build, lancement), `.gitignore` (`*.o`, binaire),
      `git init` + premier commit.
- [x] Installer les prérequis : `nasm`, `libsdl2-dev` (`sudo apt install …`).

**DoD** : `make` produit `vitsika` sans warning ; `make test` passe ; lancement
sans crash (au moins en mode headless).

### Phase 1 — Moteur fiable et testé (1–2 jours)

**Objectif** : invariants garantis, plus de régression silencieuse.

- [x] Intégrer `tests/headless.c` au dépôt + cible `make test` :
      ≥ 1 000 000 ticks, vérifie : pas d'écriture hors grille, `food_stored +
      carrying + food_qty` cohérent, `ant_count ≤ MAX_ANTS`, pas de division
      par zéro, direction ∈ [0..7], état ∈ [0..3].
- [x] Corriger la perte d'unité au recyclage `MAX_AGE` (§1.3).
- [x] Corriger l'oscillation contre les murs (`.blocked` : essayer une autre
      direction plutôt que le demi-tour systématique).
- [x] Tester `env_tick` (régénération après épuisement < 300), `spawn_food_cluster`
      (quantités 50..119 + clamp), `phero_tick`/`diffuse_field` (bornes 0..PHERO_MAX).
- [x] Tester les conversions isométriques (aller-retour `iso_tile_center` ↔
      `screen_to_tile` sur les 1 600 cases) et la caméra.

**DoD** : `make test` vert, exécution 1 M tick sans OOB (valgrind ou canaris
de fins de tableaux).

### Phase 2 — Rendu isométrique SDL2 (2–3 jours)

- [x] `rendering/render.asm` (ou dans `main.asm`) : init SDL2 (fenêtre 1280×720,
      renderer software/accelerated), boucle à 60 Hz, `SDL_PollEvent`.
- [x] Texture du monde pré-rendue (2560×1312) : tuiles isométriques
      terrain/`T_NEST`/nourriture, fromage des cases bloquantes.
- [x] Copie de la vue 960×672 depuis la texture selon `cam_x/cam_y`,
      pan à la souris/flèches.
- [x] Dessin des fourmis (position fixed-point → `iso_fixed_to_screen`,
      orientation, couleur selon état, point de nourriture si `carrying`).
- [x] `SDL_QUIT`, `Échap`, 60 FPS, pas de fuite mémoire.

**DoD** : monde, nid, nourriture, fourmis visibles et animés ; la caméra suit
le nid au démarrage ; 120 fourmis à 60 FPS.

### Phase 3 — Interface et interactions (1–2 jours)

- [x] Barre basse 48 px + panneau latéral 320 px (statistiques : nourriture
      stockée, livraisons, morts, ticks, FPS).
- [x] 5 boutons (`BTN_PAUSE`, `BTN_SPEED`, `BTN_PHERO`, `BTN_LAYER`, `BTN_RESET`)
      using `struc BUTTON` : dessin + hit-test souris.
- [x] Pause, vitesse ×1/×2/×4, overlay phéromones (`phero_food`/`phero_nest`),
      bascule couche souterraine (`TAB`, `under_tiles`), reset (`gen_world` +
      `init_colony` + reset compteurs).
- [x] Clavier : Échap quitter, flèches pan, Tab couche.

**DoD** : tous les boutons fonctionnent ; le reset relance une partie propre ;
aucun crash si on clique hors boutons.

### Phase 4 — Gameplay, contenu et équilibrage (1–2 jours)

- [x] Corriger l'équilibrage du retour au nid (voir §1.3 : 80–100 fourmis en
      RETURN) : ajuster dépôts (10/26), `ENERGY_MAX`, évaporation/diffusion,
      et/ou le mode de suivi de piste ; mesurer livraisons/1 000 ticks.
- [x] Exploiter le souterrain : couche « underground » lisible (rock/tunnel/
      queen/brood/storage), animation de la reine/couvain (pulsation des salles).
- [x] Reproduction reliée à `U_BROOD` : naissances jusqu'à `MAX_ANTS`, coût
      en nourriture stockée (`REPRO_COST`), compteurs `food_spent`/`ants_born`.
- [x] Option : événements `env_tick` (une source fraîche pousse quand le monde
      est presque épuisé).

**DoD** : partie longue (≥ 30 min) stable ; livraisons régulières ;
l'overlay souterrain est cohérent ; les compteurs racontent une histoire.

### Phase 5 — Finition et livraison (1/2–1 journée)

- [x] Passe performance (1 000 ticks/s en headless, 60 FPS en rendu).
- [x] Tests de non-régression (`make test`), README final avec captures,
      doc des contrôles, notes d'architecture (ce fichier / `docs/`).
- [x] Nettoyage (commentaires obsolètes, warnings NASM, code mort),
      `git tag v1.0`.
- [x] Script de lancement (`make run`) et paquet éventuel.

**DoD** : voir §4.

---

## 4. Critères de terminaison du projet (Definition of Done)

Le projet est terminé quand, simultanément :

1. `make` construit `vitsika` sans erreur ni warning, avec `nasm` et
   `libsdl2-dev` seuls prérequis documentés.
2. `make test` est vert (harnais headless, ≥ 1 M ticks, invariants vérifiés).
3. `./vitsika` ouvre une fenêtre 1280×720, anime 120 fourmis en isométrique
   à 60 FPS, affiche nid, nourriture, phéromones optionnelles, panneau de
   statistiques et 5 boutons opérationnels.
4. Reset, pause, vitesse, couche souterraine, pan caméra et Échap fonctionnent.
5. Une session de 30 minutes sans crash ni fuite mémoire visible ; les
   compteurs (stockée, livraisons, morts) restent cohérents.
6. `README.md` décrit install/build/run/contrôles ; `PLAN.md` est à jour ;
   premier commit git + tag `v1.0`.

---

## 5. Risques et parades

| Risque | Impact | Parade |
|---|---|---|
| Bugs d'index/registres dans la macro `TILE_IDX` | corruption, crash | vérifier `dest ≠ ty` ; tests avec canaris |
| Désalignement de pile avant appels SDL/glibc (SSE) | segfault | règle §2.3, revue de chaque `call` |
| Adressage 32 bits / PIE | écrasement silencieux | liaison `-no-pie`, `lea rdi, [symbole]` |
| Appels SDL mal déclarés (PLT, `wrt ..plt`) | crash au lancement | tester `SDL_Init` dès la phase 0 |
| Équilibrage des phéromones | simulation « morte » (trop de retours) | métriques headless, réglages chiffrés phase 4 |
| Temps perdu sur l'API SDL2 en asm | retard | isoler le rendu dans un module, interface étroite |

---

## 6. Backlog priorisé (ordre d'exécution)

1. `main.asm` données + `main` + boucle headless
2. `Makefile` + `README.md` + `.gitignore` + `git init`
3. `tests/headless.c` intégré + `make test`
4. correction perte d'unité au recyclage + oscillation murs
5. tests unitaires iso/caméra
6. fenêtre SDL2 + boucle d'événements
7. texture du monde isométrique + copie caméra
8. dessin des fourmis + nourriture + nid
9. HUD/panneau/barre + boutons + interactions
10. couche souterraine + overlay phéromones
11. équilibrage + reproduction/`MAX_ANTS`
12. finition, doc, tag v1.0
