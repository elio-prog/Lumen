# Lumen (nom provisoire) : lecteur vidéo macOS, moteur libVLC

Lecteur de fichiers vidéo locaux qui lit les formats de VLC, avec une interface aussi simple que celle du lecteur de l'app Apple TV sur Mac.
Ce n'est pas un skin VLC : les skins `.vlt` ne fonctionnent pas sur macOS. Ne pas proposer cette piste.

Priorités, dans l'ordre : facilité d'usage, fidélité visuelle à la référence, fluidité, nombre de fonctions.
Hors périmètre sans demande explicite : playlist, fichiers récents, bibliothèque, streaming, AirPlay.

## Méthode de travail

- Répondre en français. Code et identifiants en anglais, textes de l'interface en français.
- Suivre les étapes dans l'ordre (fin du fichier). S'arrêter après chacune, montrer le résultat et attendre la validation.
- Demander avant de : changer la stack ou une version, ajouter une dépendance, ajouter un contrôle permanent, s'écarter d'une mesure marquée [M].
- Noter chaque choix technique et résultat de prototype dans `docs/decisions.md`. Le lire avant de toucher au moteur, au verre ou au PiP.
- Dire clairement ce qui n'a pas été testé. Ne jamais inventer une API : vérifier l'en-tête VLCKit ou la doc Apple.

## Stack

- Swift 6, SwiftUI, macOS 26.0 minimum, Apple Silicon. Aucun code de repli pour les macOS antérieurs.
- AppKit seulement pour la fenêtre, la surface vidéo, le curseur et la fenêtre flottante.
- VLCKit **4.0.0-b1** (bêta), via SPM : `.package(url: "https://github.com/videolan/vlckit", exact: "4.0.0-b1")`.
- Projet Xcode généré par XcodeGen depuis `project.yml`. Ne pas éditer le `.xcodeproj` à la main.

```sh
xcodegen generate
xcodebuild -scheme Lumen -destination 'platform=macOS' build
xcodebuild -scheme Lumen -destination 'platform=macOS' test
```

## Architecture

```
App/Engine/    PlaybackEngine (protocole), VLCKitEngine, MockEngine
App/Player/    PlayerModel (@Observable @MainActor) : seul état lu par l'UI
App/UI/        VideoSurface, ControlsOverlay, TransportCluster, Timeline, ActionCapsule, popovers, Toast
App/Services/  IdleController, ThumbnailService (actor), NowPlayingService, PiPController
App/Design/    Tokens.swift (tailles, couleurs), Motion.swift (durées, courbes)
docs/          decisions.md, reference.png (capture du lecteur Apple TV)
```

- Seul `App/Engine/` importe VLCKit.
- Aucune taille, couleur ou durée en dur dans une vue : tout vient de `App/Design/`.
- Les callbacks VLCKit sont ramenés sur le `MainActor` avant de toucher `PlayerModel`.
- Previews et tests utilisent `MockEngine`.

## Design : disposition

[M] = mesuré sur `docs/reference.png` (plein écran, 1512 × 982 pt, @2x). [P] = proposition, ajustable à l'œil.

L'interface flotte sur la vidéo : pas de barre opaque, pas de panneau latéral. Les contrôles occupent les coins, le centre et le bas.

| Élément | Position [M] | Taille [M] | Symbole SF |
|---|---|---|---|
| PiP | haut gauche, centre (57, 100) | Ø 34 | `pip.enter` / `pip.exit` |
| Volume | haut droite, centre y 100 | capsule 149 × 34, piste 4, pouce rond | `speaker.wave.3.fill`, à droite du curseur |
| Lecture / pause | centre (756, 507) | Ø 96, icône ≈ 35 × 39 | `play.fill` / `pause.fill` |
| −10 s / +10 s | à ±144 du centre | Ø 64, icône ≈ 28 × 31 | `gobackward.10` / `goforward.10` |
| Sous-titre (année ou infos) | x 40, ligne de base 893 | ≈ 16 pt medium | |
| Titre | x 40, ligne de base 922 | ≈ 26 pt bold | |
| Capsule d'actions | bas droite, centre y 906 | hauteur 36, pas de 45 entre icônes | `list.bullet`, `captions.bubble`, `waveform.circle` |
| Timeline | x 108 → 1404, centre y 942 | épaisseur 6, pouce capsule 20 × 16 | |
| Temps écoulé / restant | de part et d'autre de la timeline | ≈ 14 pt, chiffres à chasse fixe | |

- Marges latérales : 40 pt [M]. Timeline à 40 pt du bas [M].
- En plein écran, le centre et le haut se calculent dans la zone sous l'encoche (≈ 33 pt), pas sur l'écran entier [M].
- Ancrer aux bords et au centre, jamais en coordonnées absolues.
- Fenêtre : multiplier tailles et marges par `s = clamp(hauteur / 949, 0.7, 1.0)`. Texte jamais sous 11 pt, zone cliquable jamais sous 28 pt. Fenêtre minimale 640 × 360 [P].
- Temps restant précédé de « − » (U+2212). Un clic dessus alterne restant / durée totale [P].
- Sans titre dans les métadonnées : nom du fichier sans extension. Titre long : une ligne, tronquée, sans passer sous la capsule.
- Vérifier que chaque symbole existe (`NSImage(systemSymbolName:)`) avant de l'utiliser.

### Ajouts à la référence

- **Vitesse** : 4e icône permanente de la capsule (`gauge.with.dots.needle.50percent`), remplacée par la valeur (« 1,25× ») si elle diffère de 1×. Popover : 0,5 / 0,75 / 1 / 1,25 / 1,5 / 2×.
- **Image par image** : en pause seulement, deux boutons Ø 40 à ±212 du centre (`backward.frame` / `forward.frame`). Ils disparaissent à la reprise.
- **Popover Sous-titres** : pistes (dont « Désactivés »), Taille (curseur 50 à 200 %), Délai (pas de 50 ms, valeur affichée, Réinitialiser), « Ajouter un fichier… ».
- **Popover Audio** : pistes, puis Délai avec le même composant.
- **Popover Chapitres** : nom et heure de début, chapitre actuel coché. Icône désactivée s'il n'y en a pas.
- **Vignette** : 208 × 117 pt, coins 10, heure dessous, centrée sur le pointeur, bornée aux marges.

## Design : matière et couleur

- Fonds des contrôles : `glassEffect(.regular.interactive())`, groupés dans un `GlassEffectContainer`. Le système dessine le liseré : ne pas en ajouter.
- Pas de verre sur du verre, ni sous le titre ou la timeline.
- Thème sombre forcé, aucune couleur d'accent : l'interface est blanche sur vidéo.
- Blanc à 95 % pour les icônes centrales, 85 % pour les textes, 62 % pour les icônes des coins (100 % au survol) [M].
- Timeline : partie lue blanc 100 %, reste blanc ≈ 10 % sur noir [M]. Monter à 25 % sur image claire [P].
- Dégradé noir sous l'overlay : 0 → 45 % sur le quart bas, 0 → 30 % sur les 15 % hauts [P].
- Police système via `.system`. Ne pas embarquer SF Pro.

## Interactions

- L'overlay apparaît au mouvement du pointeur. Il se masque après 3 s d'inactivité en lecture [P], avec le curseur si le pointeur est sur la vidéo.
- Il ne se masque **jamais** en pause, pendant un scrub, au survol d'un contrôle, avec un popover ouvert ou si le focus clavier / VoiceOver est dans les contrôles.
- Clic sur la vidéo : lecture / pause, après 0,25 s pour laisser passer un double-clic. Double-clic : plein écran.
- ±10 s : les clics rapprochés se cumulent (« −30 s »). Doit aussi marcher en pause.
- Timeline : clic = saut immédiat ; survol = vignette ; glisser = la vignette suit, la vidéo suit au plus toutes les 100 ms, position finale exacte au relâchement.
- Volume : glisser, défilement vertical sur la vidéo, clic sur l'icône = muet.
- Glisser-déposer sur la fenêtre : une vidéo s'ouvre, un `.srt` / `.ass` / `.vtt` s'ajoute comme sous-titres.
- Un seul popover ouvert à la fois. Échap ferme le popover, puis quitte le plein écran.
- Réglage au clavier : toast discret en haut au centre pendant 1,2 s, sans faire réapparaître l'overlay.

### Raccourcis (compatibles AZERTY, tous présents dans la barre des menus)

| Action | Touche | Action | Touche |
|---|---|---|---|
| Lecture / pause | Espace | Sous-titres oui / non | S |
| −10 s / +10 s | ← / → | Délai sous-titres −/+ | G / H |
| Image préc. / suiv. | ⇧← / ⇧→ | Taille sous-titres −/+ | ⌘− / ⌘+ |
| Chapitre préc. / suiv. | ⌘← / ⌘→ | Vitesse −/+ | ⇧↓ / ⇧↑ |
| Volume −/+ | ↓ / ↑ et ⌘↓ / ⌘↑ | Vitesse normale | R |
| Muet | M | PiP | ⌥⌘P |
| Plein écran | F et ⌃⌘F | Ouvrir | ⌘O |

## Animations

Apple ne publie pas ces valeurs. Ce sont des points de départ, à régler en comparant avec l'app TV.

| Mouvement | Valeur [P] |
|---|---|
| Overlay : apparition / disparition | fondu 0,20 s easeOut / 0,35 s easeIn |
| Bouton : survol / pressé | échelle 1,05 / 0,93, `spring(response: 0.25, dampingFraction: 0.7)` |
| Lecture ↔ pause | `.contentTransition(.symbolEffect(.replace))` |
| ±10 s | icône pivotée de 20° dans le sens du saut, puis retour |
| Timeline au survol / pendant le scrub | épaisseur 6 → 9, pouce × 1,2, 0,15 s |
| Vignette | fondu et échelle 0,96 → 1, 0,12 s |
| Popover | sort de la capsule (`glassEffectID`), `spring(response: 0.35, dampingFraction: 0.85)` |

- Toute animation est interruptible et repart de l'état courant.
- Pas d'animation sur la valeur du temps ni sur l'avancée de la timeline.
- Avec Réduire les animations : fondus seuls, sans échelle, rotation, rebond ni morphing.

## Moteur : API VLCKit 4.0.0-b1

| Fonction | API | Attention |
|---|---|---|
| Position | `time`, `position` | sauts précis, donc coûteux (pas de mode rapide exposé) : limiter la cadence pendant le scrub |
| ±10 s | `jumpBackward(_:)` / `jumpForward(_:)` (secondes) | bug signalé en pause : sinon fixer `time` |
| Vitesse | `rate` | |
| Image par image | `gotoNextFrame()` / `gotoPreviousFrame()` | attendre le délégué `…FrameSteppedWithResult` avant d'enchaîner ; l'arrière est plus lent |
| Délais | `currentVideoSubTitleDelay`, `currentAudioPlaybackDelay` | **microsecondes** : 50 ms = 50 000 |
| Taille sous-titres | `currentSubTitleFontScale` | 1,0 = 100 % |
| Pistes | `audioTracks`, `textTracks`, `selectTrack…`, `deselectAllTextTracks()` | |
| Sous-titres externes | `addPlaybackSlave(_:type:enforce:)` | |
| Chapitres | `chapterDescriptions(ofTitle:)`, `currentChapterIndex` | |
| Vignettes | `VLCMediaThumbnailer` : `snapshotTime`, `preciseSeek` | instance et média séparés du lecteur ; annuler les demandes périmées ; cache LRU |
| PiP | `VLCPictureInPictureDrawable` | annoncé sur macOS, non prouvé : voir étape 0 |

## Interdits

- API privées Apple, dont `PIP.framework`.
- Faux verre dessiné à la main, sauf si l'étape 0 prouve que `glassEffect` ne marche pas sur la vidéo.
- Nom, logo ou visuels d'Apple, d'Apple TV ou de VLC dans l'app ou son icône.
- Travail lourd sur le thread principal (vignettes, analyse de fichier).
- Déformer l'image : le rapport d'aspect est toujours conservé.

## Accessibilité

- `accessibilityLabel` français sur chaque bouton icône (« Reculer de 10 secondes »).
- Timeline ajustable avec VoiceOver, qui annonce position et durée.
- Tout est atteignable au clavier, focus visible. Respecter Réduire la transparence et Augmenter le contraste.

## Étapes

0. **Prototype jetable.** Lire un MKV HEVC 10 bits avec sous-titres ASS, puis tester :
   a. une capsule `glassEffect` floute la vidéo en mouvement (capture à l'appui). Sinon : `NSVisualEffectView`, puis noir à 45 % ;
   b. le PiP VLCKit s'ouvre, se redimensionne et se ferme. Sinon : `NSPanel` flottant maison ;
   c. l'image précédente fonctionne, latence mesurée. Sinon : saut d'une durée d'image en arrière.
1. **Moteur et fenêtre.** MP4 et MKV s'ouvrent par ⌘O et glisser-déposer. Tests du modèle au vert.
2. **Overlay statique.** Sur fond noir, 1512 × 982, en pause : positions à ±2 pt de `docs/reference.png`, hors ajouts.
3. **Masquage automatique.** Chaque condition « jamais » a son test.
4. **Transport et timeline.** Saut exact au relâchement, cumul ±10 s, y compris en pause.
5. **Vignettes.** Moins de 150 ms si en cache, interface fluide pendant la génération.
6. **Popovers.** Taille, délais, pistes et vitesse changent sans relancer la lecture.
7. **Image par image, raccourcis, toasts, touches média.**
8. **PiP**, selon la décision de l'étape 0, sans perdre la position.
9. **Finition.** Accessibilité, Réduire les animations, réglage fin des animations.

Une étape est terminée quand : build sans avertissement, tests au vert, capture de l'interface comparée à la référence, `docs/decisions.md` à jour.

## Licence

Usage personnel. Avant toute distribution : libVLC est sous LGPL (liaison dynamique, mention de licence) et le binaire VLCKit peut contenir des modules GPL. S'arrêter et demander.
