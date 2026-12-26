<p align="center"><img src="docs/captures/icone.png" width="128" alt="Icône de Lumen"></p>

# Lumen

Lecteur de fichiers vidéo locaux pour macOS, avec une interface en verre qui flotte sur l'image. Nom provisoire.

![Lumen en lecture sur une mire de test](docs/captures/etape6-popover.png)

- Lecture par libVLC, essayée avec MP4 et MKV (H.264 et HEVC 10 bits)
- Vignettes au survol de la timeline, sauts de 10 s, image par image
- Sous-titres (taille, délai, fichiers externes), pistes audio, chapitres, vitesse
- Fenêtre flottante (PiP), raccourcis, navigation au clavier

## Compiler et installer

Il faut macOS 26, un Mac Apple Silicon, Xcode 26 et [XcodeGen](https://github.com/yonaskolb/XcodeGen). Aucune app compilée n'est fournie.

```sh
./scripts/install.sh
```

Le script compile Lumen et l'installe dans Applications. VLCKit est téléchargé pendant la compilation.

Les choix techniques, mesures et points non testés sont dans [docs/decisions.md](docs/decisions.md).

## Licence

Le code de ce dépôt est sous licence [MIT](LICENSE). Il utilise [VLCKit](https://code.videolan.org/videolan/VLCKit), de VideoLAN, sous LGPL 2.1 ou ultérieure, qui n'est pas inclus ici ; son binaire peut contenir des modules GPL. Vérifiez ces licences avant de distribuer une app compilée.

Projet indépendant, sans lien avec Apple ni VideoLAN.
