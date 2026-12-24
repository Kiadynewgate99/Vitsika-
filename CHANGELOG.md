# Changelog — revue technique + nouvelle interface

## Moteur (engine/)
- **Bug majeur : les fourmis ne décidaient plus rien.** Elles naissaient avec un décalage hors grille et ne
  passaient jamais par un centre de case, seul endroit où elles décident. Seules les fourmis « recyclées »
  au nid (centre exact) fonctionnaient : les livraisons étaient surtout un artefact du recyclage.
  Désormais : naissance sur un centre de case, cap validé au centre (`dir_open`), demi-tour sur la même
  ligne en cas de blocage. Test : jamais plus de 11 ticks sans passer par un centre.
- Diffusion des phéromones à double tampon (l'ancienne passe en place dérivait vers le bas-droite).
  Test de symétrie 4 axes (échoue sur l'ancien code).
- Vitesse diagonale normalisée (1,06 au lieu de 1,41) ; plus de passage en diagonale entre deux pierres.
- Vraie mort (`alive`), durée de vie aléatoire par fourmi (plus de mort synchronisée), réutilisation des slots.
- Castes : reine (1, immobile dans sa chambre), soldats (patrouille autour du nid), ouvrières.
- Cycle larvaire : nourriture -> larve -> adulte (1 par 128 ticks). `brood_cells` mis en cache
  (fini le scan de 1600 cases à chaque livraison).
- Entretien quotidien de la colonie, jour/saison dérivés de `sim_ticks`, journal d'événements (anneau de 3).
- Œuf de secours de la reine sous 30 individus (sinon 3 graines sur 10 s'éteignaient).
- Tests : 1 M de ticks avec conservation exacte de la nourriture (livrée = stock + couvain + mangée).

## Interface (rendering/)
- `render_frame` n'appelait pas les panneaux existants et remplissait tout l'écran : réparé.
- Nouveau `rendering/hud.asm` : barre d'outils, date, réserve, panneau Colonie, journal, barre du bas,
  minicarte avec cadre caméra, infobulle. Police serif anti-aliasée avec accents et icônes pixel-art
  générées par `tools/gen_assets.py` (-> `assets/`).
- `render_compose` sépare la composition de la présentation SDL : `make tools/shot` produit une capture
  PPM sans fenêtre.

## Non fait
- Vue en coupe (terrain + souterrain dans le même bloc) ; construire/détruire/améliorer (boutons grisés).

## R2 — recrutement (réglages mesurés)
A/B « avec / sans suivi de piste » (même code, poids de phéromone forcé à 0) :
- carte normale, 30 000 ticks, 8 graines : 878 contre 687 livraisons (+28 %) ;
- source unique à 14 cases, 12 000 ticks, 12 graines : 326 contre 234 (+39 %) ;
- avant réglage (gain 9, évaporation 1/128) l'effet n'était que de +6 à +10 %.

## Plafond de population supprimé
`MAX_ANTS` (250) n'est plus qu'une borne technique (8192). Sans plafond la colonie monte à ~1 400 individus
(pic 1 486 sur 976 jours) et s'y stabilise : la limite est la fécondité de la reine (un oeuf toutes les 50
ticks, arrêtée sous 12 °C) multipliée par la durée de vie. La nourriture ne limite pas encore (le stock reste
au maximum de 600). Rendu : 2,5 ms par image avec 1 380 fourmis ; suite de tests : 38 s.

## Lisibilité des amas
- Simulation : `occ_update` compte les fourmis par case ; un `cand_weight` pondéré par la congestion
  (poids x K/(K+occ), K=4) étale la colonie ; le rayon de rôde des oisives grandit avec la population.
  À ~1 400 fourmis : part des fourmis sur des cases à >= 10 fourmis 59 % -> 0,7 %, max par case 67 -> 10.
- Rendu : tri en profondeur (tri par comptage sur x8+y8), léger décalage visuel propre à chaque fourmi,
  compteur affiché au-dessus d'une case qui garde >= 14 fourmis.

## Animation des fourmis
Repos (timers de ramassage, dépôt, repas, soin), marche, course (retour au nid), portage, reine ; cadavres
animés (frames die) pendant 600 ticks. Chaque fourmi a sa phase : plus de colonie qui marche au pas.

## Creusement et vue souterraine
- `dig_plan` / `dig_finish` (colony.asm) : besoin d'espace -> site -> ouvrier oisif (ST_GO_DIG, ST_DIG) -> case creusée.
  Capacités : stock 50/case, couvain 7/case ; sur 976 jours le stock passe de 12 à 48 cases (capacité 2 400).
- Si le creuseur meurt, le chantier est repris par un autre.
- Vue souterraine : même moteur de relief que la surface (plus de vue plate), terre pleine + galeries.

## Nourriture déposée et transport organisé
Mesure : tas de 200 unités à 13 cases du nid, matin de printemps, médiane de 10 graines.
- tout désactivé (ni odeur, ni pistes, ni rappel des nourrices) : vidé en 23 776 ticks ;
- avant réglage des pistes : 8 512 ; après (S8 plafond 1600, piste sans diffusion, évaporation 1/1024, dépôt x3) : 5 848 (moitié rentrée à 2 925).
Corrigé : l'alerte du nid se relançait à chaque butin riche, donc un stock plein n'arrêtait jamais la collecte (stock 8 644 pour une capacité de 2 550) ; le poids de piste saturait (au-delà de 600 il retombait à 300) donc aucune piste n'était préférée ; la piste diffusait en bande plate de 3 cases.
