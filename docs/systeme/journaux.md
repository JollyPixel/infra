# Journaux : journald et logrotate

Deux rôles bornent la place des journaux sur le disque : `journald` pour le
journal systemd, `logrotate` pour les journaux texte de `/var/log`.

## Journal systemd : rôle `journald`

Le journal est persistant, compressé, et borné en taille comme en durée. Sans
ces limites, il peut occuper jusqu'à un dixième du disque.

Le rôle pose `/etc/systemd/journald.conf.d/80-limits.conf` et redémarre
`systemd-journald` en cas de changement (pas en simulation).

| Directive | Variable | Défaut |
| --- | --- | --- |
| `Storage` | — | `persistent` |
| `Compress` | — | `yes` |
| `SystemMaxUse` | `journald_system_max_use` | `500M` |
| `SystemKeepFree` | `journald_system_keep_free` | `2G` |
| `SystemMaxFileSize` | `journald_system_max_file_size` | `50M` |
| `MaxRetentionSec` | `journald_max_retention` | `3month` |

**Appliquer** : `scripts/ansible-spoke site --diff --tags journald`.

**Vérifier**, sur la machine :

```bash
journalctl --disk-usage
systemd-analyze cat-config systemd/journald.conf
```

## Rotation des journaux texte : rôle `logrotate`

Le rôle installe `logrotate` et `zstd`, pose les règles communes dans
`/etc/logrotate.conf` et fait passer logrotate toutes les heures. Les règles
communes s'appliquent à tous les fichiers de `/etc/logrotate.d`, ceux de la
distribution comme ceux des rôles de service ; chaque fichier peut les
préciser.

### Règles communes

| Directive | Variable | Défaut | Effet |
| --- | --- | --- | --- |
| fréquence | `logrotate_frequency` | `weekly` | rotation à l'échéance |
| `rotate` | `logrotate_rotate` | 8 | archives gardées |
| `maxsize` | `logrotate_max_size` | `50M` | un journal plus gros tourne au passage suivant, sans attendre l'échéance |
| `su root adm`, `create` | — | — | rotation faite sous l'utilisateur `root` et le groupe `adm` ; nouveau fichier créé après rotation |
| `compress` | — | — | archives compressées |
| `compresscmd`, `compressoptions`, `compressext` | `logrotate_zstd_level` | 10 | compression par `zstd -10 -T1` (un seul cœur), extension `.zst` ; `uncompresscmd` : `unzstd` |
| `include` | — | — | `/etc/logrotate.d` |

Le fichier est contrôlé par `logrotate --debug` avant d'être posé.

### Passage horaire

Le minuteur `logrotate.timer` reçoit un complément
`/etc/systemd/system/logrotate.timer.d/override.conf` :
`OnCalendar=hourly` (`logrotate_calendar`), avec un délai aléatoire de
5 minutes. Combiné à `maxsize`, un journal qui s'emballe est coupé dans
l'heure. systemd est rechargé et le minuteur relancé en cas de changement.

### Règles des rôles de service

Un rôle de service qui écrit son propre journal texte pose son fichier dans
`/etc/logrotate.d` ; les règles communes s'y ajoutent. Aujourd'hui, seul le
rôle `clamav` le fait, pour son journal d'analyse
([antivirus.md](antivirus.md)).

**Appliquer** : `scripts/ansible-spoke site --diff --tags logrotate`.

**Vérifier**, sur la machine :

```bash
systemctl list-timers logrotate.timer
sudo logrotate --debug /etc/logrotate.conf       # simulation, rien n'est modifié
ls /var/log/*.zst /var/log/*/*.zst
```

### Pièges

- `compress` est posé dans les règles communes : tout fichier de
  `/etc/logrotate.d` est compressé par zstd, sauf s'il écrit `nocompress`.
  Les fichiers qui portent `delaycompress` gardent leur archive la plus
  récente en clair.
