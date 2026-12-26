# Peninsula — Dynamic Island pour macOS

Composant macOS 14+ inspiré de la Dynamic Island : fond noir pur `#000000`,
typographie SF Rounded, contour keyline subtil optionnel (menu Peninsula).
Swift/SwiftUI + AppKit, XcodeGen.

- **Mac avec encoche (M4 de ton pote)** : ancré au bord haut, autour de
  l'encoche physique (détection `safeAreaInsets` + zones auxiliaires).
- **Mac sans encoche (Air M1)** : pilule flottante centrée en haut.
- **Pilule flottante par défaut**, même si une encoche est détectée.
  Mode Automatique / Encoche / Pilule dans le menu barre de menus,
  choix persisté entre les lancements.
- **Rien n'est poussé ni créé comme repo sans le feu vert de Noam.**

## Géométries implémentées (spec, en points)

| État | Taille | Détail |
|---|---|---|
| Idle avec encoche | encoche physique | invisible, épouse la zone noire matérielle |
| Idle sans encoche | 125 × 37 | pilule noire pure |
| Compact | 230 × 36,67 | leading 52,33 / centre / trailing 52,33 |
| Minimal | compact + bulle 40 × 36,67 | 2e activité détachée, clic pour basculer, jusqu'à 3 activités |
| Étendu | 371 × 84…160 | radius 44, marge 20, radius interne concentrique 24, zones leading/trailing/center/bottom |
| Alerte large | 371 × 84 | batterie, silence, Bluetooth, Focus, AirDrop, HUD… |
| Alerte carrée | 160 × 160 | Touch ID / Apple Pay |

Adaptation encoche documentée : en compact sur Mac à encoche, les zones
leading/trailing gardent 52,33 pt de chaque côté de l'encoche, donc la
largeur totale vaut encoche + 104,66 pt. Un total de 230 pt ne laisserait
que ~15 pt par côté autour d'une encoche MacBook (~200 pt), inutilisable.

Interactions : survol ou clic = étendu, clic en étendu = ouvrir l'app
associée (ou épingler), clic en minimal = basculer d'activité, balayage
haut/latéral au trackpad/souris = replier sans couper l'activité,
transitions spring avec léger rebond. Glisser des fichiers sur l'île =
File Shelf.

Points de confidentialité prioritaires dans la zone noire : orange =
micro actif (CoreAudio, entrée par défaut), vert = caméra active
(CoreMediaIO), détection sans capture donc sans autorisation. Toggles de
démo dans le menu pour forcer l'affichage.

## Catalogue : réel, modèle ou démo

Architecture extensible : moniteurs réels et démos produisent le même
`PeninsulaActivity` / `PeninsulaAlert` (`PeninsulaModels.swift`), le rendu
ne connaît pas l'origine. Menu **Activités démo** et **Alertes démo** :
chaque état de la spec est testable visuellement, étiqueté démo.

### Alertes éphémères

- **Batterie & charge — réel** : branchement détecté (IOKit), « En charge »
  à gauche, pourcentage exact + icône batterie horizontale à droite, vert
  normal, jaune si économie d'énergie, rouge aux seuils 20 % / 10 %.
- **HUD volume / luminosité — réel** : CoreAudio pour le volume,
  DisplayServices privé optionnel pour la luminosité (absent = pas de HUD,
  jamais de crash). Rétroéclairage clavier : démo seulement, pas d'API
  publique fiable.
- **Bluetooth — réel partiel** : connexion d'un accessoire appairé détectée
  (IOBluetooth, nom affiché). Batterie AirPods : aucune API publique,
  l'anneau chiffré n'existe qu'en démo, jamais de valeur inventée.
- **Verrouillage / déverrouillage — réel** : notifications système
  `com.apple.screenIsLocked/Unlocked`.
- **Réseau — réel** : perte/retour de connexion (Network framework).
- **Touch ID / Apple Pay / silence / sonnerie / Focus / AirDrop reçu /
  Apple Watch / raccourci / accessoire USB-C / mode avion / hotspot —
  démo** : aucune API publique macOS ne signale ces événements à une app
  tierce (Focus et silence ne sont pas lisibles proprement, AirDrop entrant
  n'est pas observable). Rendus fidèles à la spec, déclenchables au menu.

### Activités persistantes

- **Musique — réel** : Music + Spotify via AppleScript (autorisation
  Automatisation au premier usage) : pochette, onde/égaliseur coloré en
  compact, étendu avec progression temps écoulé/restant et contrôles.
  Pas d'API publique Now Playing système (MediaRemote est privé), donc pas
  de YouTube/podcasts génériques.
- **Minuteur / chronomètre — réel** : internes, pause/reprendre/annuler,
  décompte monospace orange, son + notification en fin de minuteur.
- **Calendrier — réel** : prochain événement sous 1 h (EventKit).
- **File Shelf / AirDrop sortant — réel** : drag & drop de fichiers,
  AirDrop / Finder / vider.
- **Appels, GPS, enregistrement, dictaphone, scores, livraison/VTC, vols,
  fitness, téléchargements — modèles + démos** : aucun flux public macOS
  ne fournit ces Live Activities à une app tierce. Les modèles portent
  titre, sous-titre, trailing, progression et priorité ; brancher une
  source future = produire un `PeninsulaActivity`, zéro changement de rendu.
- **Notifications des autres apps** : aucune API publique, donc pas
  d'iMessage/WhatsApp dans l'île.

## Limites honnêtes

- App non signée/non notarisée : premier lancement clic droit > Ouvrir.
- Luminosité via API privée : OK en sideload, refusée sur le Mac App Store.
- Détection micro/caméra best effort : elle lit l'état « en cours
  d'utilisation » des périphériques par défaut, pas quelle app les utilise.
- Compilation non vérifiée sur cette machine Linux (pas de swiftc/Xcode) :
  syntaxe relue, accolades équilibrées, constantes de spec grep-vérifiées.
  Premier vrai build via le workflow ou sur le Mac de Noam, corrections
  possibles.

## Build

XcodeGen : `xcodegen generate`, puis ouvrir le projet, ou workflow
GitHub Actions fourni (`.github/workflows/build.yml`, macos-15, build non
signé, zip en artefact) — à ne pousser que sur accord de Noam.
