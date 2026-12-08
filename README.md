# TonePort Revival

Pilote et application indépendants pour **Line 6 TonePort UX2** (`0e41:4142`) sur
macOS Apple Silicon. Le projet utilise un service USB en espace utilisateur et
un plug-in Core Audio ; il ne remplace ni ne modifie l'extension noyau Line 6.

**Préversion expérimentale 0.5.0.** La capture USB de dix secondes a été
validée sur une vraie UX2 sous macOS 26.7.3. Le service continu, le pilote Core
Audio et l'application sont compilés et testés hors matériel ; leur validation
ensemble après installation reste nécessaire. La lecture audio et les aiguilles
ne sont pas encore confirmées sur la carte.

## Installation locale

1. Ouvrir `build/TonePort-Revival.pkg` et suivre l'installation macOS.
2. Ouvrir **TonePort Revival** dans Applications.
3. Choisir l'entrée, la répartition des canaux et le signal des vu-mètres.
4. Sélectionner **TonePort UX2 Revival** dans Réglages Système → Son ou dans le DAW.

L'installateur demande les droits administrateur et redémarre le service audio
macOS, ce qui interrompt brièvement le son. Il installe l'application, le service
USB et le plug-in HAL ensemble. Le service démarre automatiquement, même si la
fenêtre de réglages est fermée. Il ne change pas les périphériques audio par défaut.

Le paquet local est signé ad hoc pour les composants exécutables, sans signature
Developer ID ni notarisation. La distribution est une préversion expérimentale destinée aux tests.
Les composants ne sont pas signés Developer ID ni notarisés.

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

## Langues et indication des entrées

L’interface est disponible en français et anglais et suit la langue préférée de
macOS. Les libellés sérigraphiés sur la photo de la carte restent ceux du matériel.
Les contours cyan indiquent la source configurée et tiennent compte de la
répartition mono ; ce ne sont pas des détecteurs de câbles. Norm et Pad forment
un seul groupe instrument. Les contours deviennent pointillés hors connexion.
Le +48 V reste **inconnu** : aucune lecture USB fiable n’a été identifiée.
Le symbole « ? » remplace le voyant dessiné, sans simuler un état électrique.

## Interface native macOS

L’application utilise AppKit, une barre d’outils macOS et des contrôles système.
La navigation façade/arrière utilise `NSGlassEffectView` (Liquid Glass) sous
macOS 26, avec un matériau natif de remplacement sur les versions antérieures.
Les repères des prises séparent les microphones et Norm/Pad en façade des
entrées ligne et sorties arrière. Les visuels texturés sont des représentations assistées par IA, guidées par les photos
du modèle rouge original ; les aiguilles numériques sont dessinées séparément.
Les jauges numériques indiquent le niveau d’entrée en dBFS ; elles ne règlent pas
le gain analogique. Gain, +48 V et volumes casque/enceintes restent sur la carte.

## Répartition des entrées

Le schéma de la carte affiche la source sélectionnée et le chemin vers les deux
canaux présentés à macOS. La répartition s’applique à toutes les applications qui
utilisent l’entrée **TonePort UX2 Revival** :

| Mode | Canal gauche macOS | Canal droit macOS |
| --- | --- | --- |
| Canaux séparés | Entrée numérique 1 | Entrée numérique 2 |
| Canal 1 sur les deux côtés | Entrée numérique 1 | Entrée numérique 1 |
| Canal 2 sur les deux côtés | Entrée numérique 2 | Entrée numérique 2 |
| Canaux inversés | Entrée numérique 2 | Entrée numérique 1 |

Pour un seul micro, choisir **Microphone**, puis le canal qui reçoit le signal
sur les deux côtés. Il s’agit de mono dupliqué, pas d’une prise stéréo.
Le réglage est sauvegardé indépendamment de la source, y compris si la carte est
débranchée. Les anciennes préférences conservent leurs choix et utilisent par
défaut les canaux séparés, sans modifier le son existant.

Le schéma est fonctionnel et stylisé ; il ne mesure ni les branchements physiques
ni l’état du +48 V. Les canaux 1 et 2 désignent le flux reçu en USB ; leur
correspondance physique doit être vérifiée pour chaque source sur le matériel.
Le niveau d’entrée affiché et les aiguilles en mode entrée suivent le signal
après cette répartition. La sortie audio n’est pas modifiée.

Pour mettre à jour la version 0.1.0, quitter l’application, installer le nouveau
paquet complet, puis rouvrir l’application depuis Applications. Le paquet conserve
les préférences existantes et remplace ensemble application, service et pilote.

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


## Migration locale depuis l’ancien Line 6

La sauvegarde officielle et les commandes de retrait/restauration sont décrites
 dans `research/legacy-removal.md`. Elles restent locales ; les binaires officiels
ne sont jamais inclus dans Git ni dans le paquet. Pour cette machine de développement,
`sudo /bin/sh tools/update-local.sh` installe le paquet construit, sauvegarde puis
retire les trois composants officiels et confirme via XPC `mic` + `left-mono`.
Ce script nécessite les droits administrateur et interrompt brièvement l’audio.
Quitter les anciennes fenêtres avant de le lancer, puis rouvrir l’application
installée. Il conserve les originaux et ne force aucun redémarrage.

Pour une modification visuelle seule, suivre `app/DEVELOPMENT.md` : compiler et
relancer le bundle de développement suffit, sans réinstaller le service audio.
