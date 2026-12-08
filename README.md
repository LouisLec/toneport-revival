# TonePort Revival

Pilote et application indépendants pour **Line 6 TonePort UX2** (`0e41:4142`) sur
macOS Apple Silicon. Le projet utilise un service USB en espace utilisateur et
un plug-in Core Audio ; il ne remplace ni ne modifie l'extension noyau Line 6.

**Version locale expérimentale 0.1.0.** La capture USB de dix secondes a été
validée sur une vraie UX2 sous macOS 26.7.3. Le service continu, le pilote Core
Audio et l'application sont compilés et testés hors matériel ; leur validation
ensemble après installation reste nécessaire. La lecture audio et les aiguilles
ne sont pas encore confirmées sur la carte.

## Installation locale

1. Ouvrir `build/TonePort-Revival.pkg` et suivre l'installation macOS.
2. Ouvrir **TonePort Revival** dans Applications.
3. Choisir l'entrée et le signal à afficher sur les vu-mètres.
4. Sélectionner **TonePort UX2 Revival** dans Réglages Système → Son ou dans le DAW.

L'installateur demande les droits administrateur et redémarre le service audio
macOS, ce qui interrompt brièvement le son. Il installe l'application, le service
USB et le plug-in HAL ensemble. Le service démarre automatiquement, même si la
fenêtre de réglages est fermée. Il ne change pas les périphériques audio par défaut.

Le paquet local est signé ad hoc pour les composants exécutables, sans signature
Developer ID ni notarisation. Il n'est pas encore destiné à une diffusion publique.
La publication GitHub et Homebrew est différée jusqu'à la validation locale.

## Le dernier réglage reste le bon

Le dernier choix **Microphone / Instrument / Ligne / Instrument + micro** est
sauvegardé sur le Mac. Même comportement pour les aiguilles : entrée, sortie ou
arrêt. Le choix est réappliqué après redémarrage du service, reconnexion USB et
reprise du flux après veille. L'application lit les réglages existants à son
ouverture : elle ne rétablit jamais arbitrairement « micro » ou « instrument ».

La valeur initiale, seulement en l'absence de préférences, est micro/entrée.
Une écriture invalide ou échouée ne doit pas être présentée comme une sauvegarde
réussie. Le fichier est remplacé atomiquement et synchronisé sur disque :
`/Library/Application Support/TonePort Revival/settings.json`.

Le gain analogique et l'alimentation +48 V restent des commandes physiques.
L'application ne prétend pas lire ni modifier leur état.

## Audio

- 44 100 Hz, deux canaux d'entrée et deux de sortie.
- USB PCM16 ; présentation Float32 à Core Audio.
- Sortie silencieuse en l'absence de données de lecture.
- Reconnexion automatique et dernière source réappliquée.
- Mémoire audio anonyme transmise par XPC, sans fichier partagé public.
- Tampons bornés, aucun accès disque ou XPC dans le callback audio HAL.

Le premier choix privilégie la stabilité, pas la latence minimale. Les tailles de
sécurité et la cadence doivent être validées sur ce Mac avant un usage musical
exigeant. Pas de simulation d'amplis POD Farm, pas de 48/96 kHz dans cette version.

## Compiler et tester

Xcode/Command Line Tools et le SDK macOS sont requis, sans dépendance tierce.
La version est compilée pour l'architecture du Mac de développement.

```sh
make check       # compilation et tests, aucun accès USB matériel
make package     # produit build/TonePort-Revival.pkg ; n'installe rien
```

Les tests couvrent les préférences persistantes, les écritures échouées,
les conversions PCM, le bouclage des tampons, un vrai partage mémoire XPC,
les propriétés HAL, les démarrages/arrêts, la déconnexion simulée et le chargement
du bundle réel hors de coreaudiod. Les vérifications mémoire ASan/UBSan du moteur
ont également réussi. Ces tests ne remplacent pas l'essai installé sur matériel.

## Validation après installation

- Vérifier que l'application affiche la UX2 connectée et que les niveaux réagissent.
- Enregistrer la voix via le périphérique Core Audio et écouter le résultat.
- Lire un signal audio sur la sortie UX2, avec le volume matériel initialement bas.
- Changer la source, quitter/réouvrir l'application : le choix doit être conservé.
- Débrancher/rebrancher la carte, puis tester veille/réveil et redémarrage du Mac.
- Vérifier les aiguilles et un enregistrement prolongé sans trous ni décrochages.

Pendant que le service possède la carte, ne pas lancer en parallèle les anciens
outils `ux2-capture` ou `ux2-meters` : ils tentent d'ouvrir le même périphérique.
Les anciens WAV de test sont locaux et ne sont ni installés ni versionnés.

## Désinstallation

```sh
sudo '/Library/Application Support/TonePort Revival/uninstall.sh'
```

Cette commande retire seulement TonePort Revival et recharge l'audio macOS.
Elle conserve les préférences et ne touche pas au pilote officiel Line 6.

## Architecture et sources

- `service/` : moteur USB continu, service XPC et persistance.
- `driver/` : AudioServerPlugIn Core Audio.
- `app/` : application native AppKit.
- `include/PROTOCOL.md` : contrat de communication.
- `tests/` : tests hors matériel.
- `packaging/` : installation et désinstallation.
- `src/` : outils exploratoires de capture et de diagnostic.
- `research/*.md` : observations et limites de l'analyse du protocole.

GPL-2.0-only, sauf mention compatible dans un fichier. Voir `LICENSE` et `NOTICE`.
Le pilote Linux [sound/usb/line6](https://github.com/torvalds/linux/tree/master/sound/usb/line6)
est la référence pour l'initialisation USB. Aucun binaire propriétaire Line 6,
firmware, code DSP propriétaire ou désassemblage n'est redistribué.
