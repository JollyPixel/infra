# Node.js par nvm : rôle `nvm`

Node.js est installé par nvm, sous un compte sans privilège, et Ansible n'en
fixe que la **version majeure**. Les versions mineures et correctives ne sont
jamais écrites dans le dépôt : la dernière de la majeure est installée, puis
tenue à jour sur la machine par une tâche planifiée. Les mises à jour de
l'OS ne couvrent pas un Node.js installé par nvm.

## Variables

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `nvm_node_major` | 26 | version majeure ; changer ce nombre, c'est changer de majeure |
| `nvm_user` | `node` | compte système qui possède nvm et Node.js, et sous lequel tournent les applications ; ni mot de passe, ni accès SSH |
| `nvm_home` | `/srv/node` | dossier du compte |
| `nvm_dir` | `/srv/node/.nvm` | dossier de nvm |
| `nvm_auto_update` | `true` | active la tâche planifiée |
| `nvm_auto_update_calendar` | `Mon *-*-* 04:30:00` | échéance de la mise à jour |
| `nvm_release_api`, `nvm_source_url`, `nvm_files` | API et dépôt GitHub de nvm | source de nvm |

## Ce que fait le rôle

1. crée le compte `node` (système, mot de passe verrouillé) et ses dossiers ;
2. **installe nvm une seule fois** : la dernière publication est résolue sur
   le poste (la tâche est déléguée au poste, qui joint l'API GitHub), puis
   la machine télécharge `nvm.sh`, `nvm-exec` et `bash_completion` de cette
   version. nvm n'est pas remplacé ensuite ; pour le renouveler, supprimer
   `nvm.sh` sur la machine et rejouer le rôle ;
3. charge nvm dans le `.bashrc` du compte ;
4. pose le script `/srv/node/bin/nvm-node-update` ;
5. lance ce script si aucune version `v<majeure>.*` n'est installée ;
6. pose `nvm-node-update.service` et `nvm-node-update.timer` et active le
   minuteur (ou l'arrête si `nvm_auto_update` est faux) ;
7. affiche la version de Node.js en service.

### Le script `nvm-node-update`

Sous le compte `node` :

1. `nvm install <majeure>` : installe la dernière version de la majeure ;
2. `nvm alias default <majeure>` : en fait la version par défaut ;
3. désinstalle **toute autre version**, ancienne majeure comprise ;
4. vide le cache des téléchargements de nvm.

Sans le nettoyage, chaque mise à jour laisserait plusieurs centaines de Mo
sur le disque. Le script est sans effet si tout est en place.

### Mise à jour planifiée

`nvm-node-update.timer` lance le script chaque lundi à 04:30, avec un délai
aléatoire d'une heure ; `Persistent=true` rattrape une échéance manquée. Le
service attend le réseau (`network-online.target`) et tourne sous le compte
`node`. Une application doit être redémarrée pour profiter d'une nouvelle
version.

## Appliquer et vérifier

```bash
scripts/ansible-spoke site --diff --tags nvm
```

Sur la machine :

```bash
sudo -u node bash -c '. /srv/node/.nvm/nvm.sh && node --version && nvm ls'
systemctl list-timers nvm-node-update.timer
journalctl -u nvm-node-update
```

## Pièges

- Changer `nvm_node_major` installe la nouvelle majeure, en fait la version
  par défaut et désinstalle l'ancienne : une application qui tourne encore
  sur l'ancienne version doit être redémarrée.
- La machine n'a que de l'IPv6. Le téléchargement de nvm vise
  `raw.githubusercontent.com` depuis la machine, celui de Node.js le miroir
  par défaut de nvm (`nodejs.org`) ; seule la résolution de la version de nvm
  passe par le poste. Ces services doivent rester joignables en IPv6.
