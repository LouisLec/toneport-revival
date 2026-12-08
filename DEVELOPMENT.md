# Développement du remplacement UX2

## Objectif et périmètre

Rendre utilisable la TonePort UX2 originale (USB 0e41:4142) sur ce Mac Apple
Silicon sous macOS 26.7.3 : capture, lecture, choix de l'entrée et vu-mètres
physiques. L'intégration Core Audio viendra après validation du transport USB.
Les simulations d'amplis et licences POD Farm ne font pas partie du transport.

## Résultats matériels acquis

Le test `ux2-probe --open` lancé par l'utilisateur a réussi : lecture des
descripteurs, ouverture normale puis fermeture du périphérique. Le même test
échoue dans l'environnement de l'agent à la création du client USB. Les tests
réels doivent donc être lancés par l'utilisateur ; ne pas confondre compilation
et validation sur matériel.

Descripteurs rapportés par le matériel : configuration 1, interface audio 0,
alternatives 0 à 4 ; interface 1 séparée pour les commandes de pédale.

| Alternative audio | Endpoint OUT 0x01 | Endpoint IN 0x82 |
| --- | ---: | ---: |
| 0 | 0 octet | 0 octet |
| 1 | 192 octets | 200 octets |
| 2 | 180 octets | 188 octets |
| 3 | 288 octets | 300 octets |
| 4 | 270 octets | 282 octets |

Tous ces endpoints sont isochrones, intervalle 1. La correspondance 44,1 kHz /
16 bits stéréo pour l'alternative 2 vient du pilote Linux, pas du descripteur
USB seul. Le format utile des paquets reçus doit encore être confirmé.

## Méthode d'analyse

L'extension propriétaire installée est examinée en lecture seule. Ses symboles
C++ sont conservés ; `nm` et `llvm-objdump` permettent de reconstruire des
fonctions en pseudocode. Cela n'est pas une récupération du code source original.
Les rapports notent les adresses et séparent faits observés, inférences et
hypothèses. `tools/inspect-installed.sh` reproduit le relevé.

SHA-256 du binaire analysé :
`13decc79a845bb2a112b514668eba2d2b524383e551cac7aa3cba9311636c35e`.

Les agents se répartissent l'analyse du transport, celle des vu-mètres et
l'implémentation du test de capture. Les observations sont intégrées seulement
après revue ; les fonctions du driver couvrant d'autres produits Line 6 ne
doivent pas être attribuées automatiquement à la UX2.

## Jalons vérifiables

1. **Acquis** : accès USB depuis un processus utilisateur, sans saisie forcée.
2. **Transport validé sur matériel** : initialisation et capture WAV de dix secondes
   avec sortie numérique silencieuse ; 10 500 paquets reçus sans erreur.
3. **À valider** : voix intelligible (signal mesuré faible), fonctionnement prolongé
   et comportement lors d'une déconnexion. Durée et débit du premier WAV corrects.
4. **À développer** : lecture audio, suivi d'horloge, tampon borné et duplex stable.
5. **Commande brute implémentée, test matériel en attente** : aiguilles. Reste à
   développer le rendu depuis les niveaux, la calibration propre à cette carte
   et les indicateurs de saturation. Protocole identifié dans `research/meters.md`.
6. **À développer** : publication Core Audio, puis interface utilisateur et
   installation/désinstallation réversibles.

Le prototype ne désinstalle pas Line 6, ne modifie pas SIP et n'écrit pas de
firmware. Une réinitialisation de session ou un choix d'entrée est un changement
volatile ; cela doit néanmoins être indiqué dans la commande de test.

## Références de protocole

- https://github.com/torvalds/linux/blob/master/sound/usb/line6/toneport.c
- https://github.com/torvalds/linux/tree/master/sound/usb/line6
- Headers IOUSBLib du SDK Xcode installé.
- Rapports dans `research/` issus du binaire local, pour les fonctions absentes
  du pilote Linux (notamment les aiguilles).

Respecter la licence GPL-2.0-only pour le code dérivé du pilote Linux et conserver
les attributions. Les fichiers d'inspection du binaire restent locaux ; ils ne
sont pas des fichiers source redistribuables du fabricant.

## Integration 0.1.0

The project now contains service/engine.c, service/main.m, persistent settings,
an AppKit app, an XPC shared-memory ABI, a Core Audio HAL bundle and an installer.
`make check` covers settings reload/failure, PCM conversion, real XPC shmem mapping,
ring wrap/coherence, HAL object contracts/IO and the real compiled bundle factory.

This supersedes the earlier "not implemented" milestones above: implementation
is present, but installed-system/hardware validation remains outstanding for
playback, persistent configuration through reboot, sleep/wake and needle motion.
Do not treat in-process HAL tests as evidence that coreaudiod has loaded the bundle.


## Deferred product direction

After the native UI is complete and local audio validated, investigate an optional
amp/effects module. Keep USB transport, routing/persistence and DSP separate.
Select open-source engines and models only after checking each redistribution
license; do not assume weights/presets share the engine's license. This is future
scope requested by the user, not part of the current UI work.
