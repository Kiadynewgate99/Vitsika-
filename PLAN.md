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

---

# Redéfinition du rig des fourmis (atlas « Ant Rig 2D pixel art »)

| Phase | Contenu | État |
|-------|---------|------|
| **P0** | Pipeline d'assets : atlas -> 46 cadres nettoyés, échelle jeu, palette partagée, 2 banques (ouvrière sombre / soldat rouge), pivot au sol, table d'animations (`assets/ants.inc`), `make test` vérifie le rig ; affichage de la frame idle miroir à la place des 3 points | **fait** |
| P1 | Moteur d'animation : horloge par fourmi, état -> animation (idle à l'arrêt/chargement, walk, run quand elle retourne au nid, carry si elle porte), fps de `ants.inc` | à faire |
| P2 | Orientation : 8 caps iso (miroir + frames *turn* pour face/dos), transition de cap sur 2-3 frames | à faire |
| P3 | Événements : naissance, *hurt*, *die* (cadavre qui reste N ticks), *attack* (soldats vs prédateurs, quand ils existent) | à faire |
| P4 | Castes : reine (*special* 0 couronne, abdomen *special* 2) dans la vue souterraine, mâle/ailée éventuel, remap de palette par banque | à faire |
| P5 | Perf/qualité : tri par profondeur, ombre portée, zoom caméra x2, blit rapide (pas de test alpha par pixel) | à faire |

Régénérer : `python3 tools/gen_ants.py` (atlas dans `assets/ant_atlas.png`). Paramètres en tête du script :
`SCALE`, `NCOLORS`, découpage des panneaux.

---

# Map art (cible : vue en coupe de la maquette « Colonie de fourmis en pleine activité »)

| Phase | Contenu | État |
|-------|---------|------|
| **MA-P1** | Surface en bloc de terre (champ de hauteurs) : colonnes avec parois stratifiées, sable/roche/végétation, chambres et tunnels creusés en cuvettes visibles, dalle de terre sous le bord de la carte ; fourmis, nourriture et marqueurs posés sur le relief (interpolation bilinéaire) | **fait** |
| **MA-P2** | Décor généré (`tools/gen_decor.py`) : monticule d'entrée, 3 rochers, 2 buissons, touffes et cailloux, 3 tailles de tas de graines (dynamiques), œufs et grains dans les chambres, reine couronnée visible dans sa cuvette | **fait** |
| **MA-P3 (partiel)** | Matière : terrain texturé par pixel en coordonnées monde (`tools/gen_terrain.py` : grain, taches, strates, rampes de couleur) -> plus aucun aplat par case ; parois à strates, liseré de lumière, occlusion au pied ; ombres sous les fourmis ; décor plus dense (fleurs) | **fait** |
| MA-P3b | Lumière dynamique : ombrage par face selon l'heure, lueur des chambres | à faire |
| MA-P4 | Tunnels en galeries (voûte, profondeur variable), tri de profondeur des fourmis derrière les parois | à faire |
| MA-P5 | Cycle jour/nuit, saisons (teinte), eau | à faire |

Limites de MA-P1 : les fourmis sont dessinées après le terrain, donc une fourmi au fond d'une cuvette peut
passer devant la paroi qui devrait la cacher (corrigé en MA-P4).

---

# Réalisme : un vrai système de colonie (conditions réelles)

| Phase | Contenu | État |
|-------|---------|------|
| **R1** | Biologie de base : climat (saison + heure -> température), faim individuelle et repas pris dans le stock, métabolisme et vieillissement ralentis au froid, orientation par intégration de trajet **avec erreur d'odomètre** (plus de position du nid connue de toute fourmi), reconnaissance du nid à 3 cases, répartition des tâches par âge (nourrices / fouilleuses), couvain réel (œuf -> larve -> nymphe -> adulte) nourri par les nourrices, la reine pond selon température et réserves, mort de faim, champs de flux (BFS) pour circuler dans le nid | **fait** |
| **R2** | Recrutement : dépôt proportionnel à la qualité de la source et décroissant avec la distance, évaporation selon la température, choix quadratique saturant, éclaireuses qui ignorent parfois la piste. Le code était déjà dans l'arbre de travail ; réglages revus par mesure A/B (`PHERO_WEIGHT_SHIFT` 9->7, évaporation 1/128 -> 1/512) : +28 % de livraisons sur la carte normale, +39 % avec une source unique éloignée, 300 livraisons en 10 460 ticks au lieu de 14 856 | **fait** |
| R3 | Nécrophorie : cadavres (frames *die*), transport vers un dépotoir, hygiène du nid | à faire |
| R4 | Prédateurs et alarme : araignée / fourmilion, phéromone d'alarme, soldats qui défendent (frames *attack* / *hurt*) | à faire |
| **R5** | Creusement : tous les 256 ticks la colonie vérifie son espace (stock >= 75 % ou couvain >= 75 %), choisit la case de roche libre la plus proche du centre de la chambre concernée, un ouvrier oisif la creuse (900 ticks, animation d'attaque), la case rejoint la chambre ; capacité du stock = 50 par case (12 cases au départ -> 600), couvain 7 par case ; événement dans le journal ; monde reconstruit | **fait** |
| **MA-souterrain** | Vue isométrique du souterrain : surface retirée, roche = terre pleine stratifiée, galeries et chambres creusées en relief, seules les fourmis dans le nid visibles | **fait** |
| R6 | Météo : pluie quotidienne par saison (RNG séparé), −4 °C, fourrage bloqué, pistes lavées, pourriture accélérée, rendu de pluie | **fait (LOT 1)** |
| R6b | Humidité jouable, canicule, neige | à faire |
| R7 | Colonies rivales, raids | à faire |

---

# Rig des fourmis (atlas) — animation

| Phase | Contenu | État |
|-------|---------|------|
| P0 | Pipeline d'assets, banques ouvrière / soldat | fait |
| **P1** | Animation par état : repos (5 frames, horloge murale), marche (8), course vers le nid (7), portage d'une charge (4), reine couronnée ; cycle de jambes sur l'horloge propre de chaque fourmi, phase décalée par indice | **fait** |
| P2 | 8 caps isométriques avec frames *turn* (face / dos) | à faire |
| **P3 (partiel)** | Mort : les cadavres restent 600 ticks et jouent les 4 frames *die* ; *hurt* / *attack* en attente des prédateurs (R4) | partiel |
| P4 | Reine : pondeuse (abdomen *special* 2), mâles | à faire |
| P5 | Perf : blit sans test alpha par pixel, zoom | à faire |

---

## R5b — creusement parallèle, galeries, nouvelles chambres, logement (état vérifié)
Déjà présent dans l'arbre de travail (non écrit pendant cette conversation), vérifié par la suite de tests :
file de chantiers (`DIG_QUEUE_MAX` 96, `MAX_JOBS` 4 ouvriers en parallèle), nouvelle chambre sur un site de roche libre
de 7x7 reliée au tunnel le plus proche (x puis y), chambres de stockage, de couvain et **pièces d'habitation**
(`U_ROOM`, 10 fourmis par case ; sans logement la reine ne pond plus). Tests : 3 cases creusées avec jusqu'à 3 ouvriers
simultanés, nouvelle chambre = 4 galeries + 7 cases, tout connecté ; sur 976 jours 63 cases creusées, stock 2 550,
logement 1 750.

---

## NF — nourriture déposée par le joueur et transport organisé
| Élément | État |
|---------|------|
| Outil **Nourrir** (bouton + clic gauche sur la carte, clic droit pour quitter) : pile de 200 unités sur 3x3 cases, curseur translucide, choix de la case sous le curseur avec le relief (`pick_tile`) | fait |
| Perception : odeur de la pile jusqu'à 2 cases (niveaux 3/2/1) ; événements « repérée après N ticks », « tout est rentré en N ticks » ; panneau de suivi (rentrée / au sol / porteuses) ; compteur au-dessus du tas | fait |
| Recrutement : alerte du nid quand la nourriture déposée rentre ; les butineuses **et les nourrices sans tâche** sortent ; les pistes (dépôt x3, sans diffusion, évaporation 1/1024, choix monotone) guident les suivantes | fait |
| Nourriture naturelle variée et périssable (graines, insectes, carcasses, fruits), spawn saisonnier, pluie | **fait (LOT 1)** ;
| rareté réellement limitante (recalibrage de l'équilibrage post-LOT 1) | à faire |
