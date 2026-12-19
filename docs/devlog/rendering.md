# Journal de développement — Rendu & HUD

Notes de chantier accumulées pendant le développement de la branche.

- 2026-12-19 07:49 — relief par champ de hauteurs: interpolation bilinéaire fourmis
- 2026-12-19 08:08 — parois stratifiées: rampes de couleur par profondeur
- 2026-12-19 08:27 — terrain texturé par pixel en coordonnées monde
- 2026-12-19 08:46 — liseré de lumière + occlusion au pied des parois
- 2026-12-19 09:05 — monticule d'entrée du nid: placement relatif au nid
- 2026-12-19 09:24 — décor: rochers/buissons/touffes, graines fixes
- 2026-12-19 09:43 — ombres sous les fourmis: alpha du rig
- 2026-12-19 10:02 — tri en profondeur par comptage (x8+y8): stabilité
- 2026-12-19 10:40 — décalage visuel propre à chaque fourmi (anti-amas)
- 2026-12-19 11:00 — compteur au-dessus des cases à >= 14 fourmis
- 2026-12-19 11:19 — hud: barre d'outils 6 boutons + zones cliquables
- 2026-12-19 11:38 — hud: date/saison/température dérivées de sim_ticks
- 2026-12-19 11:57 — hud: panneau Colonie (castes, santé, réserve)
- 2026-12-19 12:16 — hud: journal d'événements, anneau de 3 entrées
- 2026-12-19 12:35 — hud: minicarte avec cadre caméra
- 2026-12-19 12:54 — police serif anti-aliasée, accents FR complets
- 2026-12-19 13:32 — icônes pixel-art générées (tools/gen_assets.py)
- 2026-12-19 13:51 — render_compose séparé de la présentation SDL
- 2026-12-19 14:10 — tools/shot: capture PPM headless sans fenêtre
- 2026-12-19 14:30 — rig: pivot au sol (20,23), cellule 41x25
- 2026-12-19 14:49 — rig: 46 frames nettoyées x 2 banques de palette
- 2026-12-19 15:08 — anim repos: timers ramassage/dépôt/repas/soin
- 2026-12-19 15:27 — anim marche/course/portage selon l'état
- 2026-12-19 15:46 — cadavres animés (frames die) pendant 600 ticks
- 2026-12-19 16:24 — phase par fourmi: fin de la marche au pas
- 2026-12-19 16:43 — blit rapide sans test alpha par pixel
- 2026-12-19 17:02 — vue souterraine: même moteur de relief que la surface
- 2026-12-19 17:21 — texture monde 2560x1312 pré-rendue, copie caméra
- 2026-12-19 17:40 — caméra: bornes + centrage nid au démarrage
- 2026-12-19 18:00 — iso: aller-retour 1600 cases, erreur max 0
- 2026-12-19 18:19 — reine couronnée visible dans sa cuvette (souterrain)
- 2026-12-19 18:38 — tas de graines dynamiques: 3 tailles selon quantité
- 2026-12-19 19:16 — curseur Nourrir translucide sur la case survolée
- 2026-12-19 19:35 — pick_tile: case sous le curseur avec le relief
- 2026-12-19 19:54 — fps compteur hud: mesure lissée
- 2026-12-19 20:13 — palette partagée rig/décor: cohérence des teintes
