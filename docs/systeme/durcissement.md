# Durcissement de l'OS : rôle `hardening`

Durcissement de base : paramètres du noyau, modules inutiles, images
mémoire, mises à jour de sécurité automatiques, journal d'audit. sshd,
AppArmor, antivirus et pare-feu ont chacun leur rôle.

## Ce qu'il fait

| Élément | Fichier ou service | Contenu |
| --- | --- | --- |
| Paquets | — | `auditd`, `unattended-upgrades` (`hardening_packages`) |
| Noyau | `/etc/sysctl.d/80-hardening.conf` | `hardening_sysctl`, appliqué par `sysctl --system` en cas de changement |
| Modules | `/etc/modprobe.d/hardening.conf` | pour chaque module de `hardening_disabled_modules` : `install <module> /bin/false` et `blacklist <module>` |
| Images mémoire | `/etc/security/limits.d/80-hardening.conf` | `* hard core 0` |
| Images mémoire | `/etc/systemd/coredump.conf.d/80-hardening.conf` | `Storage=none`, `ProcessSizeMax=0` |
| Mises à jour | `/etc/apt/apt.conf.d/20auto-upgrades` | listes rafraîchies et mises à jour sans surveillance chaque jour, nettoyage du cache APT tous les 7 jours |
| Services | `auditd`, `unattended-upgrades` | activés et démarrés (sautés en simulation) |
| Rapporteur de plantages | `apport` et ses unités (`hardening_masked_units`) | arrêtés et masqués |
| Contrôle | `sysctl -n` | chaque paramètre du rôle est relu sur la machine ; un écart fait échouer le rôle |

### Paramètres du noyau

| Domaine | Paramètres |
| --- | --- |
| Noyau | `kernel.kptr_restrict = 2`, `kernel.dmesg_restrict = 1`, `kernel.yama.ptrace_scope = 1`, `kernel.unprivileged_bpf_disabled = 1`, `kernel.randomize_va_space = 2` |
| Fichiers | `fs.protected_hardlinks = 1`, `fs.protected_symlinks = 1`, `fs.protected_fifos = 2`, `fs.protected_regular = 2`, `fs.suid_dumpable = 0` |
| IPv4 | pas de routage, SYN cookies, ICMP vers diffusion ignoré, `rp_filter`, ni redirections ni routage par la source, paquets « martiens » journalisés |
| IPv6 | pas de routage, ni redirections ni routage par la source |

`accept_ra` n'est pas touché : la route IPv6 par défaut en dépend.

cloud-init pose aussi `/etc/sysctl.d/90-host.conf` (pas de routage, pas de
redirections) ; les valeurs sont cohérentes avec celles du rôle.

### Modules désactivés

Protocoles réseau rares : `dccp`, `sctp`, `rds`, `tipc`. Systèmes de fichiers
exotiques : `cramfs`, `freevxfs`, `hfs`, `hfsplus`, `jffs2`, `udf`. Stockage
USB : `usb-storage`.

## Appliquer et vérifier

```bash
scripts/ansible-spoke site --diff --tags hardening
```

Sur la machine :

```bash
sysctl kernel.kptr_restrict net.ipv6.conf.all.forwarding
systemctl status auditd unattended-upgrades
cat /var/log/unattended-upgrades/unattended-upgrades.log
```

## Pièges

- Le rapporteur de plantages de la distribution (`apport`) remet
  `fs.suid_dumpable` à 2 à chaque démarrage : c'est un redémarrage de contrôle
  qui l'a montré. Le rôle le masque, et relit désormais la valeur réelle de
  chaque paramètre plutôt que de se fier au fichier posé.
- Un paramètre absent du noyau de la machine fait échouer ce contrôle : le
  retirer de `hardening_sysctl` plutôt que de l'ignorer.

- Un module déjà chargé le reste jusqu'au redémarrage : le fichier modprobe
  n'empêche que les chargements suivants.
- Les mises à jour sans surveillance couvrent les paquets de l'OS, pas
  Node.js installé par nvm ([../services/nodejs.md](../services/nodejs.md)).
- Aucune alerte : un échec de mise à jour ne se voit qu'en se connectant.
