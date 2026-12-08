# Développer sans réinstaller tout le pilote

L’application de réglages est un client AppKit/Objective-C du service XPC installé.
Elle n’ouvre pas la carte USB et ne possède pas le flux audio. Le service reste
actif lorsque cette application quitte.

## Interface seulement

```sh
cd /Users/louislec/toneport-revival
make build/app.stamp
```

Quitter l’ancienne fenêtre, puis ouvrir `build/TonePort Revival.app` dans le
Finder. On peut utiliser directement cette application de développement avec le
service installé : aucun paquet, aucun mot de passe administrateur, aucun
redémarrage de macOS ou de Core Audio n’est nécessaire pour un changement visuel.
Les sources de l’interface et les assets sont copiés dans le bundle au build ;
les changements deviennent visibles au prochain lancement de ce bundle.

Cette application Objective-C/AppKit ne fournit pas de hot reload automatique.
Le cycle est **modifier → compiler → relancer l’application**. Les SwiftUI
Previews ne s’appliquent pas directement à cette interface. Une boucle de
recompilation/relancement automatique serait possible ultérieurement, sans
interrompre le service audio, mais n’est pas encore fournie.

Attention aux copies : la version dans Applications et celle dans build peuvent
être différentes. Fermer les aperçus avant d’ouvrir celle que l’on vient de
compiler évite de confondre leurs fenêtres.

## Réglages sans redémarrage

Changer la source, la répartition des canaux ou le mode des aiguilles passe par
XPC. Le service enregistre puis applique ces réglages pendant son fonctionnement.
Il les recharge au redémarrage et à la reconnexion de la carte. Cela ne nécessite
ni recompilation ni réinstallation.

L’outil de contrôle utilise exactement le même protocole :

```sh
make build/ux2-control
./build/ux2-control status
./build/ux2-control --mic1-dual
```

`--mic1-dual` vérifie d’abord que le service expose le routage, puis envoie en une
seule demande `source=mic` et `channelMode=left-mono`. Il ne modifie pas le choix
des aiguilles. Le canal USB 1 est dupliqué sur les deux canaux remis à Core Audio :
il s’agit de mono au centre, pas de deux prises micro distinctes. Confirmer le
signal réel à l’écoute/enregistrement après application.

Si le service est encore celui de la version 0.1, l’outil refuse la mutation et
demande une mise à jour. Une interface récente ne peut pas ajouter à elle seule
une fonctionnalité absente de ce service. La réponse confirme la sauvegarde et
la configuration demandée, pas la présence d’un signal électrique dans Mic 1.

Codes de sortie : 0 succès confirmé (ou lecture seule), 1 accès/délai, 2 arguments,
3 service ancien, 4 réponse invalide/refus, 5 réglages retournés non conformes.
En cas de délai après une écriture, le résultat est inconnu : relire `status`
avant de réessayer. Chaque échange est borné à cinq secondes.

## Moteur USB et service

Modifier le moteur ou le service exige de reconstruire son exécutable et de
redémarrer le service installé. Le flux audio est alors brièvement interrompu.
Une mise à jour complète par le paquet reste le chemin pris en charge ; elle
conserve le fichier de préférences. Ce n’est pas nécessaire pour les changements
AppKit seuls.

## Plug-in Core Audio et ABI

Le plug-in HAL est chargé dans `coreaudiod`. Modifier son binaire demande une
mise à jour du bundle installé et un rechargement de Core Audio. Cela interrompt
l’audio des applications. Le paquet réalise ces opérations ensemble.

Lorsque le format mémoire partagé change (`UX2_ABI`), le service et le HAL doivent
être mis à jour ensemble : une version incompatible est rejetée. Le protocole
XPC des réglages reste distinct ; une application récente sait signaler un
service trop ancien au lieu d’afficher un faux succès.

Le redémarrage du Mac n’est donc pas le cycle normal de développement. Il peut
rester nécessaire pour achever le retrait d’une ancienne extension noyau Line 6
encore chargée, ce qui est un sujet différent du développement de cette UI.
