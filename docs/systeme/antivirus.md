# Antivirus : rôle `clamav`

ClamAV à la demande : **pas de démon résident** `clamd`, qui garde la base de
signatures en mémoire (plus d'un Go) et n'a pas sa place sur une petite
instance. Les signatures sont tenues à jour par `freshclam` ; une analyse
planifiée parcourt une liste de dossiers.

## Ce qu'il fait

1. installe `clamav` et `clamav-freshclam` ;
2. active `clamav-freshclam.service` (mise à jour des signatures) ;
3. pose la rotation du journal d'analyse dans `/etc/logrotate.d/clamav-scan` ;
4. pose `clamav-scan.service` et `clamav-scan.timer` dans
   `/etc/systemd/system`, recharge systemd et active le minuteur.

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `clamav_scan_paths` | `/home`, `/root`, `/etc`, `/opt`, `/srv`, `/tmp`, `/var/tmp` | dossiers analysés |
| `clamav_scan_calendar` | `Sun *-*-* 03:00:00` | échéance de l'analyse |
| `clamav_log_file` | `/var/log/clamav/scan.log` | journal de l'analyse |

### Analyse planifiée

| Unité | Réglage |
| --- | --- |
| `clamav-scan.timer` | chaque dimanche à 03:00, heure de Paris (fuseau explicite, `clamav_scan_timezone`) ; `Persistent=true` : une échéance manquée (machine arrêtée) est rattrapée au démarrage |
| `clamav-scan.service` | `clamscan --recursive --infected --no-summary --cross-fs=no --log=<journal> <dossiers>` ; priorité basse (`Nice=19`, E/S en `idle`) ; ne démarre que si la base de signatures `/var/lib/clamav/main.cvd` existe |

`clamscan` rend le code 1 quand il trouve au moins un fichier infecté :
l'unité passe alors en échec, visible par `systemctl --failed`. Rien n'est
supprimé ni mis en quarantaine.

### Rotation du journal

Le journal de l'analyse appartient au rôle `clamav`, sa rotation aussi :
mensuelle, 6 archives, compressées, fichier recréé en `640 root adm`, sans
erreur s'il manque ni rotation s'il est vide. Les règles communes du rôle
`logrotate` (taille maximale, compression zstd) s'y ajoutent
([journaux.md](journaux.md)).

## Appliquer et vérifier

```bash
scripts/ansible-spoke site --diff --tags clamav
```

Sur la machine :

```bash
systemctl list-timers clamav-scan.timer
systemctl status clamav-freshclam
sudo systemctl start clamav-scan        # analyse immédiate
systemctl --failed                      # une analyse qui a trouvé un fichier infecté
sudo tail /var/log/clamav/scan.log
```

## Pièges

- Sur une instance neuve, la première analyse ne se lance pas tant que
  `freshclam` n'a pas téléchargé la base (`ConditionPathExists`).
- Aucune alerte : un fichier infecté ne se voit qu'en se connectant.
