# Node.js par nvm : rôle `nvm`

Node.js est installé par nvm, sous un compte sans privilège, et Ansible n'en
fixe que la **version majeure**. Les versions mineures et correctives ne sont
jamais écrites dans le dépôt : la dernière de la majeure est installée, puis
tenue à jour sur la machine par une tâche planifiée. Les mises à jour de
l'OS ne couvrent pas un Node.js installé par nvm.

Node.js ne vient que de nvm : les paquets de la distribution sont écartés
d'APT, et les services désignent la version en service par un **lien
stable**, `/srv/node/current`, jamais par un dossier de version.

## Données

`vars.nvm.services` de l'instance, lu sous `services.nvm.services`
(`nvm_services`) : les unités systemd qui utilisent Node.js, par exemple
`["<application>.service"]` pour le service posé par le rôle `runner`
([runner.md](runner.md)). Elles sont arrêtées avant la mise à jour planifiée et
relancées par le filet de sécurité décrit plus bas. Liste vide ou absente :
aucun service déclaré.

## Variables

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `nvm_node_major` | 26 | version majeure ; changer ce nombre, c'est changer de majeure |
| `nvm_user` | `node` | compte système qui possède nvm et Node.js ; ni mot de passe, ni accès SSH |
| `nvm_home` | `/srv/node` | dossier du compte |
| `nvm_dir` | `/srv/node/.nvm` | dossier de nvm |
| `nvm_current` | `/srv/node/current` | lien stable vers la version en service ; c'est lui que désignent les unités et les scripts (`/srv/node/current/bin/node`) |
| `nvm_apt_excluded` | `nodejs`, `nodejs-doc`, `npm`, `libnode*`, `node-*` | paquets de la distribution écartés d'APT |
| `nvm_auto_update` | `true` | active la mise à jour planifiée |
| `nvm_auto_update_calendar` | `Sun *-*-* 04:30:00` | échéance de la mise à jour (format `OnCalendar`, sans fuseau) |
| `nvm_auto_update_timezone` | `Europe/Paris` | fuseau ajouté aux deux échéances du rôle |
| `nvm_services` | `services.nvm.services`, sinon vide | services Node.js à arrêter puis relancer |
| `nvm_services_restart_calendar` | `Sun *-*-* 06:00:00` | échéance du filet de sécurité |
| `nvm_release_api`, `nvm_source_url`, `nvm_files` | API et dépôt GitHub de nvm | source de nvm |

## Ce que fait le rôle

1. pose `/etc/apt/preferences.d/nvm` : les paquets de `nvm_apt_excluded`
   reçoivent la priorité `-1`, pour toutes les origines. Aucune installation
   ni mise à jour de l'OS ne peut alors poser un second Node.js ;
2. crée le compte `node` (système, mot de passe verrouillé) et ses dossiers
   `/srv/node`, `/srv/node/.nvm` et `/srv/node/bin`, en `0755` : **lisibles
   par tous**, pour qu'une application qui tourne sous un autre compte puisse
   exécuter Node.js ;
3. **installe nvm une seule fois** : la dernière publication est résolue sur
   le poste (la tâche est déléguée au poste, qui joint l'API GitHub), puis
   la machine télécharge `nvm.sh`, `nvm-exec` et `bash_completion` de cette
   version. nvm n'est pas remplacé ensuite ; pour le renouveler, supprimer
   `nvm.sh` sur la machine et rejouer le rôle ;
4. charge nvm dans le `.bashrc` du compte ;
5. pose le script `/srv/node/bin/nvm-node-update` (`root:node`, `0750`) et la
   procédure `/usr/local/sbin/nvm-node-maintenance` (`root`, `0750`,
   contrôlée par `bash -n`) ;
6. lance `nvm-node-update` sous le compte `node` si aucune version
   `v<majeure>.*` n'est installée ou si le lien `/srv/node/current` manque ;
7. pose `nvm-node-update.service` et `nvm-node-update.timer`, et active le
   minuteur (ou l'arrête si `nvm_auto_update` est faux) ;
8. si des services sont déclarés, pose et active `nvm-services-start.service`
   et `nvm-services-start.timer` ; sinon, les retire ;
9. affiche la version de `/srv/node/current/bin/node`.

### Le script `nvm-node-update`

Sous le compte `node` :

1. `nvm install <majeure>` : installe la dernière version de la majeure ;
2. `nvm alias default <majeure>` : en fait la version par défaut ;
3. déplace le lien `/srv/node/current` vers cette version, d'un seul geste
   (lien temporaire puis `mv -T`) : un service qui démarre à ce moment trouve
   l'ancienne ou la nouvelle version, jamais un lien absent ;
4. désinstalle **toute autre version**, ancienne majeure comprise ;
5. vide le cache des téléchargements de nvm.

Sans le nettoyage, chaque mise à jour laisserait plusieurs centaines de Mo
sur le disque. Le script est sans effet si tout est en place.

### Mise à jour planifiée

`nvm-node-update.timer` lance `nvm-node-update.service` **chaque dimanche à
04:30, heure de Paris** (`OnCalendar=Sun *-*-* 04:30:00 Europe/Paris`), sans
délai aléatoire ni rattrapage (`Persistent=false`). Le service attend le
réseau (`network-online.target`), dure 20 minutes au plus
(`TimeoutStartSec=20min`) et écrit dans le journal sous l'identifiant
`nvm-node-update`. Il lance en root `/usr/local/sbin/nvm-node-maintenance`,
qui :

1. **arrête les services déclarés** (`systemctl stop`, un par un ; un échec
   est signalé sans interrompre la suite) ;
2. **arrête tout autre processus qui exécute un binaire de nvm** (exécutable
   sous `/srv/node/.nvm/versions/`) : `SIGTERM`, jusqu'à 30 secondes
   d'attente, puis `SIGKILL` pour les restants ;
3. lance `nvm-node-update` sous le compte `node` (`runuser`) ;
4. affiche la version désormais en service.

**Rien n'est relancé.** Les services repartent après le redémarrage de la
machine qui suit la mise à jour de l'OS, le dimanche à 05:00
([../systeme/mises-a-jour.md](../systeme/mises-a-jour.md)) : un service
déployé par le rôle `runner` est démarré par son déploiement
([runner.md](runner.md)) ; tout autre service doit être activé au démarrage
(`enabled`). Pendant cette fenêtre, Caddy affiche
sa page de maintenance aux visiteurs des sites concernés
([caddy.md](caddy.md#page-de-maintenance)).

### Filet de sécurité

Si la machine n'a pas redémarré (mise à jour de l'OS en échec, redémarrage
désactivé), `nvm-services-start.timer` lance le dimanche à 06:00 (heure de
Paris) `systemctl start` sur les services déclarés : sans effet s'ils tournent
déjà. Ces deux unités ne sont posées que si `services.nvm.services` n'est pas
vide. Un processus Node.js lancé hors d'un service déclaré, arrêté à
l'étape 2, n'est relancé par personne.

## Écrire une unité qui utilise Node.js

- désigner `/srv/node/current/bin/node` (ou un binaire de
  `/srv/node/current/bin/`), jamais `/srv/node/.nvm/versions/node/v…` : ce
  dossier disparaît à la mise à jour suivante ;
- activer l'unité au démarrage (`WantedBy=multi-user.target`), sauf si le
  rôle `runner` la démarre ;
- la déclarer dans `vars.nvm.services` de l'instance, puis
  `scripts/tofu-spoke apply` et `--tags nvm`.

## Appliquer et vérifier

```bash
scripts/ansible-spoke site --diff --tags nvm
```

Sur la machine :

```bash
/srv/node/current/bin/node --version
readlink /srv/node/current
sudo -u node bash -c '. /srv/node/.nvm/nvm.sh && nvm ls'
apt-cache policy nodejs npm                     # priorité -1 : jamais installé
systemctl list-timers nvm-node-update.timer nvm-services-start.timer
journalctl -u nvm-node-update                   # arrêts, installation, version
```

`sudo systemctl start nvm-node-update` lance la procédure à la main :
**elle arrête les services Node.js et ne les relance pas** ; les relancer
ensuite par `sudo systemctl start <service>`.

## Pièges

- Changer `nvm_node_major` puis jouer le rôle installe la nouvelle majeure,
  déplace le lien et désinstalle l'ancienne **sans arrêter les services** :
  ceux qui tournent gardent l'ancien binaire, supprimé du disque, jusqu'à leur
  redémarrage. Les redémarrer aussitôt après.
- Un échec de `nvm-node-update` (réseau, miroir de Node.js) laisse les
  services arrêtés jusqu'au redémarrage de 05:00, ou jusqu'au filet de
  sécurité de 06:00 ; ils repartent alors sur la version précédente, toujours
  en place.
- La machine n'a que de l'IPv6. Le téléchargement de nvm vise
  `raw.githubusercontent.com` depuis la machine, joignable par NAT64
  (`githubusercontent.com` est dans `network_nat64_domains`,
  [../reseau/nat64.md](../reseau/nat64.md)) ; celui de Node.js vise le miroir
  par défaut de nvm (`nodejs.org`), qui doit rester joignable en IPv6. Seule
  la résolution de la version de nvm passe par le poste.
