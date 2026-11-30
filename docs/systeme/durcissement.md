# Durcissement de l'OS : rôle `hardening`

Durcissement de base, inspiré du référentiel CIS Ubuntu (niveau 1) et du
guide ANSSI de configuration d'un système GNU/Linux (niveaux minimal et
intermédiaire) : paramètres du noyau, modules inutiles, limites et images
mémoire, sessions interactives, droits des fichiers sensibles, journal
d'audit, heure et clavier de la console, mises à jour de sécurité
automatiques.

Les autres couches ont leur rôle : sshd (`sshd`), mot de passe de la console
série (`console`), AppArmor (`apparmor`), antivirus (`clamav`), pare-feu
(`firewall`), journal systemd (`journald`), rotation des journaux
(`logrotate`), tunnel d'administration (`wireguard`).

## Ce qu'il fait

| Élément | Fichier ou service | Contenu |
| --- | --- | --- |
| Paquets | — | `auditd`, `unattended-upgrades`, `chrony` (`hardening_packages`) |
| Fuseau horaire | `timedatectl` | `hardening_timezone` (`Europe/Paris`), posé seulement s'il diffère |
| Heure | `chrony.service` | activé et démarré (sources NTS de la distribution) |
| Clavier de la console | `/etc/default/keyboard` | disposition `hardening_keyboard_layout` (`fr`), enregistrée pour le démarrage (`setupcon --save-only`) et appliquée aux consoles virtuelles |
| Noyau | `/etc/sysctl.d/80-hardening.conf` | `hardening_sysctl`, appliqué par `sysctl --system` en cas de changement |
| Modules | `/etc/modprobe.d/hardening.conf` | pour chaque module de `hardening_disabled_modules` : `install <module> /bin/false` et `blacklist <module>` |
| Images mémoire | `/etc/security/limits.d/80-hardening.conf` | `core 0`, souple et stricte, pour `*` **et pour root** (le caractère générique ne s'applique pas à root) |
| Images mémoire | `/etc/systemd/coredump.conf.d/80-hardening.conf` | `Storage=none`, `ProcessSizeMax=0` |
| Gestionnaire systemd | `/etc/systemd/system.conf.d/80-hardening.conf` | `DefaultLimitCORE=0` (services), `CtrlAltDelBurstAction=none` |
| Unités inutiles | `hardening_masked_units` | `apport` et ses unités, `ModemManager` : arrêtés et masqués s'ils existent |
| Ctrl-Alt-Suppr | `ctrl-alt-del.target` | masqué : la combinaison ne redémarre plus la machine |
| `/dev/shm` | `/etc/fstab` | `nosuid,nodev,noexec`, appliqué par `systemd-remount-fs` |
| Sessions interactives | `/etc/profile.d/80-hardening.sh` | `umask 027` (`hardening_umask`), `TMOUT=900` en lecture seule (`hardening_session_timeout`) |
| Bannières | `/etc/issue`, `/etc/issue.net` | avertissement `hardening_banner`, sans version de l'OS |
| Droits | fichiers sensibles | `passwd`, `group` 0644 ; `shadow`, `gshadow` 0640 `root:shadow` ; `sshd_config`, `crontab` 0600 ; `/etc/cron.*` 0700 |
| crontab | `/etc/cron.allow` | `hardening_cron_allow` : root seul |
| Comptes | `getent` | contrôle : aucun compte sans mot de passe, root seul en UID 0 |
| Journal d'audit | `/etc/audit/rules.d/80-hardening.rules` | `hardening_audit_rules`, chargées par `augenrules --load` |
| Mises à jour | `/etc/apt/apt.conf.d/20auto-upgrades` | listes rafraîchies et mises à jour sans surveillance chaque jour, nettoyage du cache APT tous les 7 jours |
| Services | `auditd`, `unattended-upgrades` | activés et démarrés (sautés en simulation) |
| Contrôles | `sysctl -n`, `auditctl -l`, `findmnt` | chaque paramètre du noyau est relu ; les règles d'audit doivent être chargées ; `/dev/shm` doit être en `noexec` |

### Paramètres du noyau

| Domaine | Paramètres |
| --- | --- |
| Noyau | `kernel.kptr_restrict = 2`, `kernel.dmesg_restrict = 1`, `kernel.yama.ptrace_scope = 1`, `kernel.unprivileged_bpf_disabled = 1`, `kernel.randomize_va_space = 2`, `kernel.kexec_load_disabled = 1`, `net.core.bpf_jit_harden = 2` (lisible par root seulement : le contrôle final tourne en root) |
| Images mémoire | `kernel.core_pattern = \|/bin/false`, `fs.suid_dumpable = 0` |
| Terminaux, mémoire | `dev.tty.ldisc_autoload = 0`, `dev.tty.legacy_tiocsti = 0`, `vm.unprivileged_userfaultfd = 0` |
| Fichiers | `fs.protected_hardlinks = 1`, `fs.protected_symlinks = 1`, `fs.protected_fifos = 2`, `fs.protected_regular = 2` |
| IPv4 | pas de routage, SYN cookies, RFC 1337, ICMP vers diffusion et réponses ICMP erronées ignorés, `rp_filter`, ni redirections (même « sûres ») ni routage par la source, paquets « martiens » journalisés |
| IPv6 | pas de routage, ni redirections ni routage par la source |

`accept_ra` n'est pas touché : la route IPv6 par défaut en dépend.
`kernel.modules_disabled` n'est pas posé : WireGuard et nftables chargent
leurs modules à la demande, après le démarrage.

cloud-init pose aussi `/etc/sysctl.d/90-host.conf` (pas de routage, pas de
redirections) ; les valeurs sont cohérentes avec celles du rôle.

### Modules désactivés

Protocoles réseau rares : `dccp`, `sctp`, `rds`, `tipc`, `atm`, `can`,
`appletalk`, `ax25`, `netrom`, `rose`, `x25`, `ieee802154`, `n_hdlc`.
Systèmes de fichiers exotiques : `cramfs`, `freevxfs`, `hfs`, `hfsplus`,
`jffs2`, `udf`. Bus et périphériques absents d'une machine virtuelle :
`usb-storage`, `firewire-core`, `thunderbolt`, `bluetooth`, `vivid`.
Ne pas y ajouter `squashfs` (snapd), `vfat` (`/boot/efi`), `wireguard` ni les
modules `nf_*`/`nft_*`.

### Journal d'audit

Règles par clé (`ausearch -k <clé>`) :

| Clé | Ce qui est journalisé |
| --- | --- |
| `identity`, `pam`, `sudoers`, `sshd` | écriture dans les comptes, PAM, sudoers, configuration de sshd |
| `logins`, `session` | `lastlog`, `wtmp`, `btmp` |
| `network`, `firewall`, `wireguard`, `apparmor` | nom de machine, `hosts`, netplan, `nftables.conf`, `/etc/wireguard`, profils AppArmor |
| `time` | `settimeofday`, `clock_settime`, `/etc/localtime` (pas `adjtimex`, que chrony appelle sans cesse) |
| `modules` | chargement et retrait de modules, exécution de `kmod` |
| `cron`, `systemd` | `crontab`, `/etc/cron.d`, `/etc/systemd/system` |
| `mounts` | montages par un utilisateur connecté |
| `user_emulation` | exécution avec élévation de privilège (chaque `sudo`, y compris ceux d'Ansible) |

Les règles ne sont pas verrouillées (`-e 2`) : Ansible peut les recharger sans
redémarrage.

### Clavier et fuseau

Le fuseau `Europe/Paris` est posé par cloud-init au premier démarrage ; le
rôle le tient. La disposition `fr` ne concerne que la console texte `tty1`,
celle de la console graphique du fournisseur. La **console série** reçoit des
caractères déjà traduits par le clavier du poste : sa disposition est celle du
navigateur, quel que soit ce réglage.

## Variables

| Variable | Défaut |
| --- | --- |
| `hardening_packages` | `auditd`, `unattended-upgrades`, `chrony` |
| `hardening_timezone` | `Europe/Paris` |
| `hardening_keyboard_model`, `hardening_keyboard_layout` | `pc105`, `fr` |
| `hardening_keyboard_variant`, `hardening_keyboard_options` | vides |
| `hardening_disabled_modules` | voir ci-dessus |
| `hardening_masked_units` | unités d'`apport`, `ModemManager.service` |
| `hardening_sysctl` | voir ci-dessus |
| `hardening_umask` | `027` |
| `hardening_session_timeout` | `900` secondes ; `0` : pas de fermeture |
| `hardening_banner` | avertissement en deux lignes |
| `hardening_cron_allow` | `[root]` |
| `hardening_audit_rules` | voir ci-dessus |

## Appliquer et vérifier

```bash
scripts/ansible-spoke site --diff --tags hardening
```

Sur la machine :

```bash
sysctl kernel.kptr_restrict kernel.core_pattern net.ipv6.conf.all.forwarding
systemctl status auditd unattended-upgrades chrony
sudo auditctl -l
sudo ausearch -k user_emulation --start today
findmnt /dev/shm
timedatectl
localectl
chronyc tracking
cat /var/log/unattended-upgrades/unattended-upgrades.log
```

## Pièges

- Le rapporteur de plantages de la distribution (`apport`) remet
  `fs.suid_dumpable` à 2 à chaque démarrage : c'est un redémarrage de contrôle
  qui l'a montré. Le rôle le masque, et relit désormais la valeur réelle de
  chaque paramètre plutôt que de se fier au fichier posé.
- Un paramètre absent du noyau de la machine fait échouer ce contrôle : le
  retirer de `hardening_sysctl` plutôt que de l'ignorer.
- `kernel.kexec_load_disabled` ne revient à 0 qu'au redémarrage : pour
  installer kdump, le retirer de `hardening_sysctl` puis redémarrer.
- Un module déjà chargé le reste jusqu'au redémarrage : le fichier modprobe
  n'empêche que les chargements suivants.
- `DefaultLimitCORE` vaut pour les services démarrés après le rechargement de
  systemd ; les services déjà lancés le prennent à leur redémarrage.
- `TMOUT` ferme un shell inactif à l'invite au bout de 15 minutes, y compris
  dans une fenêtre tmux ; une commande en cours n'est pas interrompue.
- `umask 027` ne s'applique qu'aux shells interactifs : un fichier créé à la
  main avec `sudo` n'est plus lisible par les autres comptes, Ansible et les
  services ne sont pas concernés.
- `/etc/cron.allow` réserve `crontab` à root : les tâches planifiées des
  services passent par des minuteurs systemd.
- Ctrl-Alt-Suppr envoyé par la console du fournisseur ne redémarre plus la
  machine : passer par la console Scaleway (redémarrage de l'instance).
- Les mises à jour sans surveillance couvrent les paquets de l'OS, pas
  Node.js installé par nvm ([../services/nodejs.md](../services/nodejs.md)).
- Aucune alerte : un échec de mise à jour ne se voit qu'en se connectant.
