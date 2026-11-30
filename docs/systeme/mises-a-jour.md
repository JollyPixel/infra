# Mises à jour de l'OS : rôle `auto_update`

Deux mécanismes se complètent :

| Mécanisme | Rôle | Fréquence | Portée | Redémarrage |
| --- | --- | --- | --- | --- |
| `unattended-upgrades` | `hardening` | chaque jour | mises à jour de sécurité | non |
| `auto-update.timer` | `auto_update` | chaque dimanche à 02:00, heure de Paris | **tous** les paquets de l'OS | oui, systématique par défaut |

Le premier ferme vite les failles ; le second fait le reste (correctifs non
liés à la sécurité, paquets hors de l'origine de sécurité) et fait démarrer
la machine sur le noyau et les bibliothèques à jour. Ni l'un ni l'autre ne
couvre Node.js installé par nvm ([../services/nodejs.md](../services/nodejs.md)).

## Choix

- **Unité et minuteur systemd dédiés**, plutôt que l'option
  `Unattended-Upgrade::Automatic-Reboot-Time` d'unattended-upgrades. Celle-ci
  ne redémarre que si un paquet le demande, dépend de l'heure à laquelle
  `apt-daily-upgrade.timer` se déclenche (délai aléatoire) et ne porte que
  sur les origines autorisées. Un minuteur dédié donne une heure fixe, un
  redémarrage systématique possible, et ne touche pas à la configuration de
  sécurité du rôle `hardening`.
- **Fuseau explicite dans l'échéance** : `OnCalendar=Sun *-*-* 02:00:00 Europe/Paris`.
  L'heure reste 02:00 à Paris même si le fuseau de la machine change.
- **`apt-get dist-upgrade`** et non `upgrade` : un nouveau noyau ou une
  nouvelle dépendance s'installent, au lieu d'être retenus.
- **Journal systemd** (`SyslogIdentifier=auto-update`), persistant et borné
  par le rôle `journald` : aucun fichier texte, donc aucune règle de
  rotation à poser. APT écrit en plus son propre historique dans
  `/var/log/apt/`, tourné par la règle de la distribution.
- **Pas de rattrapage** par défaut (`Persistent=false`) : une échéance
  manquée parce que la machine était arrêtée provoquerait sinon une mise à
  jour et un redémarrage juste après le démarrage suivant.

## Ce qu'il fait

1. contrôle les variables, puis fait valider l'échéance et le fuseau par
   `systemd-analyze calendar` **sur la machine** (y compris en simulation) ;
2. pose le script `/usr/local/sbin/auto-update` (contrôlé par `bash -n`) ;
3. pose `auto-update.service` et `auto-update.timer` dans
   `/etc/systemd/system`, recharge systemd et active le minuteur (sauté en
   simulation) ;
4. affiche la prochaine échéance.

### Déroulé d'une exécution

| Étape | Commande |
| --- | --- |
| Reprise d'une installation interrompue | `dpkg --configure -a`, seulement si `dpkg --audit` signale un paquet à moitié installé |
| Listes des paquets | `apt-get update` |
| Mise à jour complète | `apt-get dist-upgrade` |
| Nettoyage | `apt-get autoremove --purge` (anciens noyaux compris ; apt garde le noyau en service et le précédent) |
| Redémarrage | `shutdown --reboot +<délai>` : annonce aux sessions ouvertes, puis redémarrage |

Tout se fait sans question : `DEBIAN_FRONTEND=noninteractive`, et les
fichiers de configuration modifiés localement sont conservés
(`--force-confdef --force-confold`, `UCF_FORCE_CONFFOLD=1`). Si une autre
opération APT tient le verrou (unattended-upgrades, `apt-daily`), le script
l'attend jusqu'à `auto_update_lock_timeout` secondes.

**Toute erreur arrête le script avant le redémarrage** : l'unité passe en
échec, visible par `systemctl --failed`, et la machine continue de tourner
sur l'état précédent. Redémarrer après une installation ratée (noyau ou
initramfs incomplet) risquerait une machine qui ne démarre plus.

### Variables

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `auto_update_enabled` | `true` | minuteur actif ; `false` l'arrête et le désactive |
| `auto_update_calendar` | `Sun *-*-* 02:00:00` | échéance (format `OnCalendar`), sans fuseau |
| `auto_update_timezone` | `Europe/Paris` | fuseau ajouté à l'échéance ; obligatoire |
| `auto_update_persistent` | `false` | rattraper au démarrage une échéance manquée |
| `auto_update_reboot` | `always` | `always` (systématique), `if-required` (si `/run/reboot-required` existe), `never` |
| `auto_update_reboot_delay` | `2` | minutes entre l'annonce du redémarrage et le redémarrage |
| `auto_update_autoremove` | `true` | retirer les paquets devenus inutiles |
| `auto_update_lock_timeout` | `1800` | attente du verrou de dpkg, en secondes |
| `auto_update_timeout` | `2h` | durée maximale d'une exécution (`TimeoutStartSec`) |
| `auto_update_script` | `/usr/local/sbin/auto-update` | chemin du script |

Avec `auto_update_reboot` autre que `always`, `needrestart` redémarre les
services qui utilisent une bibliothèque remplacée (`NEEDRESTART_MODE=a`) ;
avec `always`, il se contente de les lister, le redémarrage de la machine
suivant.

## Calendrier des tâches planifiées

| Tâche | Échéance |
| --- | --- |
| `logrotate` | toutes les heures |
| `apt-daily` (listes) et `apt-daily-upgrade` (unattended-upgrades) | chaque jour, heures aléatoires de la distribution |
| **`auto-update`** | **dimanche 02:00**, redémarrage quelques minutes plus tard |
| `clamav-scan` | dimanche 03:30, délai aléatoire de 30 minutes |
| `nvm-node-update` | lundi 04:30, délai aléatoire d'une heure |

L'analyse antivirus commence après le redémarrage tant que la mise à jour
dure moins d'une heure et demie environ.

## Appliquer et vérifier

```bash
scripts/ansible-spoke site --diff --tags auto_update
```

Sur la machine :

```bash
systemctl list-timers auto-update.timer        # prochaine échéance
systemctl cat auto-update.timer auto-update.service
systemd-analyze calendar --iterations=5 'Sun *-*-* 02:00:00 Europe/Paris'
journalctl -u auto-update -b -1                # dernière exécution (démarrage précédent)
journalctl --list-boots | tail -3              # le redémarrage du dimanche
systemctl --failed                             # une mise à jour en échec
tail /var/log/apt/history.log
```

**`sudo systemctl start auto-update` redémarre la machine** : à ne lancer
qu'en connaissance de cause. Pour voir ce qui serait mis à jour sans rien
installer : `apt list --upgradable`.

## Pièges

- **Passage à l'heure d'été** (dernier dimanche de mars) : 02:00 n'existe
  pas à Paris ce jour-là, et systemd saute l'échéance ; la mise à jour a lieu
  le dimanche suivant. Au passage à l'heure d'hiver, 02:00 existe deux fois :
  une seule exécution. À vérifier avec la version de systemd de la machine :
  `systemd-analyze calendar --base-time='<samedi précédent> 12:00' --iterations=2 '<échéance>'`.
- **Sessions ouvertes** : elles reçoivent l'annonce du redémarrage, puis sont
  coupées. Une commande longue lancée le dimanche vers 02:00 est perdue ;
  `sudo shutdown -c` annule un redémarrage annoncé.
- **Mise à jour en échec** : pas de redémarrage, pas d'alerte ; cela ne se voit
  qu'en se connectant (`systemctl --failed`). Une exécution interrompue par
  `auto_update_timeout` laisse dpkg à moitié installé : l'exécution suivante
  le reprend, ou `sudo dpkg --configure -a` à la main.
- **Mises à jour progressives d'Ubuntu** (« phased updates ») : `apt-get`
  peut retenir quelques jours un paquet en cours de diffusion ; il passe une
  semaine suivante.
- **Après redémarrage**, les services se relancent seuls (sshd, nftables,
  WireGuard, Caddy). Une mise à jour qui casserait l'un d'eux, sshd ou
  WireGuard surtout, laisse la console série du fournisseur comme accès de
  secours.
- Ansible ne fixe aucune version : ce rôle n'installe ni ne retient aucun
  paquet nommé.
