# Décisions techniques

## Étape 0 : prototype (26 décembre 2026)

Environnement : macOS 26.5.2, Xcode 26.6, Swift 6.3.3, VLCKit 4.0.0-b1.
Fichier de test : MKV 1080p à 23,976 i/s, HEVC Main 10 (`yuv420p10le`), une image clé toutes les 120 images au plus, AAC, sous-titres ASS (mire synthétique).
Second fichier : un film en MKV 1080p, H.264 8 bits, 24 i/s, 2 h 02, E-AC-3, 6 pistes SRT.
Le code est dans `Prototype/` (jetable). Captures dans `docs/captures/etape0/`.

### Résultats

| Essai | Résultat |
|---|---|
| Lecture HEVC 10 bits + ASS | Oui. Décodage matériel VideoToolbox. Styles, couleurs et rotation ASS corrects. |
| a. `glassEffect` sur la vidéo | **Oui**, avec les deux sorties vidéo (`verre-*.png`). Pas de repli nécessaire. |
| b. PiP VLCKit | **Non.** `pictureInPictureReady` n'est jamais appelé. |
| c. Image précédente | **Oui**, exacte à l'image près. Pas de repli nécessaire. |

### b. PiP : pourquoi, et quoi à la place

libVLC a bien un contrôleur PiP qui prévoit macOS, mais son Makefile ne le compile que pour iOS et tvOS (`HAVE_IOS_OR_TVOS`). La classe `VLCPictureInPictureController` est absente du binaire macOS.

Deux remplaçants essayés :

| | `NSPanel` maison | `AVPictureInPictureController` (API publique) |
|---|---|---|
| Ouvrir, redimensionner, fermer | Oui (taille changée par le code) | Oui (taille changée par le code) |
| Image | Entière | Rognée : AVKit garde la taille du calque source (`pip-avkit-rogne.png`). Corrigé seulement en modifiant une vue interne d'AVKit **et** la taille de notre surface. |
| Sous-titres | Visibles | Absents du PiP, ils restent dans la fenêtre |
| Sortie vidéo | Les deux | `samplebufferdisplay` seulement |
| Contrôles | À dessiner | Ceux du système |

**Proposition : `NSPanel`**, qui est aussi le repli prévu. La surface vidéo est déplacée dans le panneau puis rendue à la fenêtre, sans relancer la lecture ni perdre la position.

### c. Image par image : mesures

Délai entre l'appel et le rappel `…FrameSteppedWithResult`. En-tête VLCKit : le rappel part quand l'image est *sur le point* d'être affichée, l'affichage réel n'est donc pas compris.

| | Médiane (40 pas) | p95 | Max |
|---|---|---|---|
| Arrière | 39 ms | 46 ms | 47 ms |
| Avant | < 1 ms | 1 à 3 ms | 5 ms |

Preuve par le compteur incrusté : 499 → 498 → 497, −40 = 457, +40 = 497 (`image-precedente.png`). 

Sur le film (images clés espacées de 2 s au plus dans l'extrait vérifié) : arrière 41 à 43 ms de médiane, p95 59 à 64 ms, max 119 ms. Avant : 1 à 8 ms de médiane. Non mesuré en 4K.

### Pièges découverts

1. **Saut en pause : l'image ne change pas.** Avec `jumpBackward` / `jumpForward` comme avec `time`, l'heure est mise à jour mais l'ancienne image reste affichée (`saut-en-pause.png`). Fixer `time` ne suffit donc pas, contrairement à ce que prévoit CLAUDE.md.
   - `gotoNextFrame()` après le saut rafraîchit l'image, mais le seul essai est tombé 5 images trop loin (365 au lieu de 360 pour 15,000 s).
   - `gotoPreviousFrame()` après un saut **annule le saut** : retour à l'ancienne position.
   - À résoudre à l'étape 4 (saut exact, ±10 s en pause).
2. **Rappel de pas non demandé.** Un saut en pause déclenche aussi un rappel `…FrameStepped`. Ne compter que les pas demandés par l'app.
3. **Rappels hors du thread principal.** Le délégué est appelé sur un thread libVLC. Une classe `@MainActor` qui s'y conforme avec `@preconcurrency` fait planter l'app : méthodes `nonisolated`, puis retour sur le `MainActor`.
4. **Sous-titres non sélectionnés à l'ouverture** pour la mire, dont la piste n'est pas marquée « par défaut ». Sur le film, la piste « Forcés » marquée par défaut est bien choisie.
5. **Options libVLC mémorisées.** VLCKit écrit ses options par défaut dans les préférences de l'app (`VLCParams`), dont `--vout=macosx` et `--verbose=4`. Passer nos options à `VLCMediaPlayer(options:)`, elles sont ajoutées à la suite.
6. **Téléchargement de VLCKit : 874 Mo**, serveur lent (environ 250 Ko/s par connexion). Le zip est maintenant dans le cache SwiftPM de ce Mac.

### Sortie vidéo : proposition

`--vout=samplebufferdisplay` au lieu de `macosx` (défaut de VLCKit). La seconde passe par OpenGL, obsolète chez Apple, et ses couleurs sont plus saturées sur les captures (mire et film) : la gestion des couleurs semble différer.

Charge processeur de l'app sur le film, en fenêtre, une seule mesure de 6 s chacune : environ 8 % d'un cœur avec `macosx`, 4 % avec `samplebufferdisplay`. Ne compte pas le travail du système (WindowServer, décodeur).

### Non testé

HDR, 4K, plein écran, redimensionnement du panneau à la souris, PiP par-dessus une autre app en plein écran, son (coupé pendant les essais).

## Étapes 1 à 9 : application (26 décembre 2026)

Réalisées à la suite, sans validation intermédiaire, à la demande de l'utilisateur. Les propositions de l'étape 0 (`NSPanel` et `samplebufferdisplay`) sont adoptées.

### Choix techniques

- **Saut en pause.** libVLC ne redessine pas l'image. On vise 300 ms avant la cible, puis on avance image par image jusqu'à celle qui la contient (`PausedSeek.swift`, logique pure et testée).
- **Reprise suivie d'un saut.** Entre `play()` et l'état « lecture » confirmé, un saut ne doit pas passer par le pas image par image : il figeait la lecture. D'où `isResuming`, avec un test.
- **Positions aberrantes.** À l'ouverture, libVLC annonce parfois la fin du fichier. Pendant 1 s après une ouverture ou un saut, une position à plus de 2,5 s de l'attendue est ignorée.
- **PiP.** Le panneau reçoit la vue vidéo elle-même. Aucune relance, position conservée.
- **Vignettes.** Une par tranche de temps, cache LRU, demande précédente annulée. `preciseSeek` est désactivé pour la vitesse : l'image vient d'une image clé proche, pas de la seconde exacte.
- **Timeline.** Un voile noir sous la piste, invisible sur noir, la garde lisible sur image claire en laissant le blanc à 10 % [M].
- **Icône de vitesse.** Quand la valeur remplace l'icône, la capsule s'élargit de 18 pt.
- **Textes d'autorisation.** macOS demande l'accès à Documents, Téléchargements, etc. **La lecture attend la réponse**, écran noir. libVLC cherche des sous-titres à côté du fichier.

### Mesures

| Critère | Résultat |
|---|---|
| Positions de l'overlay (fenêtre 1512 × 949) | Écarts de 1 pt au plus sur les éléments mesurés, sauf l'icône Chapitres : ≈ 2 pt en hauteur (glyphe) |
| Saut en pause | Image exacte sur l'horloge de libVLC (9 cibles, 2 fichiers) |
| Vignette, film 1080p de 5,6 Go | 84 à 119 ms nouvelle (9 essais), 5 ms en cache |
| Pause / reprise | Icône à jour en moins de 15 ms |
| Tests | 56, dont 10 sur le vrai moteur |

Dans la mire, l'horloge de libVLC a 23 ms d'avance sur la vidéo : la piste AAC commence à −23 ms. D'où un compteur incrusté parfois plus petit d'une image que prévu. Sans piste audio, il tombe pile.

### Limites de libVLC constatées

1. **Taille des sous-titres** : sans effet sur l'ASS, qui impose la sienne. Le curseur est alors grisé. Sur SRT, elle s'applique à la réplique suivante, pas à celle affichée.
2. **Réplique SRT en cours** : après un saut au milieu d'une réplique, elle peut ne pas s'afficher.
3. **Vitesse** : prend effet après 1 à 2 s.

### Écarts avec CLAUDE.md

- `jumpBackward` / `jumpForward` ne sont pas utilisés, et fixer `time` ne suffit pas en pause.
- `VLCMediaPlayerTrack` s'appelle `VLCMediaPlayer.Track` en Swift.

### Non expliqué

Une lecture s'est mise en pause sans ordre, une seule fois, avec deux instances ouvertes. Non reproduit en 8 essais. Peut-être un clic ou une touche média pendant l'essai.

### Non testé

Glisser-déposer réel depuis le Finder, touches média du clavier, VoiceOver à l'oreille, Réduire la transparence, défilement pour le volume, qualité du son (les essais visuels étaient muets), redimensionnement du PiP à la souris, HDR, 4K, écran externe.

### Piloter l'app en debug

`LUMEN_REFERENCE=1` reproduit la capture de référence. `LUMEN_COMMANDS=<fifo>` accepte des commandes texte (`App/Window/DebugSupport.swift`). Absents de la version Release.

## Réglage des animations

Quatre styles comparés à l'œil par l'utilisateur dans une version d'essai (Actuel, Sobre, Souple, Vif). **Retenu : Actuel**, les valeurs [P] de CLAUDE.md, sans changement. Les autres styles et le menu d'essai sont retirés.

## Accessibilité

- **Clavier.** Par défaut, macOS réserve Tab aux champs de texte : aucun contrôle n'était atteignable. Les boutons sont maintenant `focusable(interactions: .edit)`, dans tous les cas. Espace et Retour activent. Un popover ouvert au clavier prend le focus et le rend au bouton à la fermeture. Un clic de souris libère le focus, sinon l'overlay resterait affiché.
- **Curseurs.** Timeline, volume et taille ne sont pas sur le trajet de Tab : les flèches servent déjà de raccourcis (±10 s, volume) et ⌘+ / ⌘− règlent la taille.
- **Focus visible.** Anneau blanc cerné de noir : le bleu du système se voyait mal sur certaines images et était rogné dans les listes.
- **VoiceOver.** Les curseurs dessinés à la main étaient de type inconnu. `accessibilityRepresentation` les présente comme de vrais `Slider` (position ±10 s, volume ±5 %, taille ±10 %). Arbre relu par l'API d'accessibilité, popovers Sous-titres, Audio et Vitesse compris.
- **Réduire les animations.** L'icône lecture / pause et le popover font un simple fondu.
- **Augmenter le contraste.** Icônes et textes à 100 %, piste de la timeline renforcée.
- Les deux modes ont été simulés (`LUMEN_REDUCE_MOTION`, `LUMEN_CONTRAST`, debug seulement), sans changer les réglages du Mac. Réduire la transparence est laissé au système, qui gère `glassEffect`.

## Icône

Un triangle de lecture blanc et deux halos gris sur fond noir. Dessin original. Fichier en couches `App/Resources/AppIcon.icon` (Icon Composer) ; aperçu : `docs/captures/icone.png`.
Le liseré clair du bord est celui que macOS 26 ajoute aux icônes. Il a été retiré un temps par une icône personnalisée posée sur l'app installée, puis remis à la demande de l'utilisateur : le contournement est supprimé.

## Installation

`scripts/install.sh` compile en Release et installe `/Applications/Lumen.app` (signature locale ad hoc, ni Developer ID ni notarisation). L'ancienne copie `build/Lumen.app` est supprimée.

## Publication

Code source public sous licence MIT, sans app compilée ni VLCKit. `docs/reference.png` (capture d'un lecteur d'Apple) reste sur le Mac, hors du dépôt. Distribuer une app compilée demanderait encore de vérifier les licences LGPL et GPL.
