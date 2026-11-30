# SSH et console série

Deux accès au compte d'administration : SSH par clé, chemin normal, et la
console série du fournisseur avec un mot de passe, accès de secours. Les deux
sont posés une première fois par cloud-init, puis tenus par Ansible (rôles
`sshd` et `console`).

## Rôle `sshd`

**Ce qu'il fait** : pose `/etc/ssh/sshd_config.d/10-host.conf`, même contenu
que celui de cloud-init, désormais tenu par Ansible. `sshd_config.d` est
inclus en tête de `sshd_config` : la première valeur lue l'emporte (`10-`
avant `50-cloud-init`). Le fichier est contrôlé par `sshd -t` avant d'être
posé, sshd est rechargé, puis le rôle vérifie la configuration effective
(`sshd -T`) : pas de mot de passe, pas d'authentification interactive, pas de
root, clé publique exigée.

| Directive | Valeur |
| --- | --- |
| `PermitRootLogin` | `no` |
| `PubkeyAuthentication`, `AuthenticationMethods` | `yes`, `publickey` |
| `PasswordAuthentication`, `KbdInteractiveAuthentication`, `PermitEmptyPasswords` | `no` |
| `AllowUsers` | `sshd_allow_users` : le compte d'administration |
| `AllowAgentForwarding`, `AllowTcpForwarding`, `X11Forwarding` | `no` |
| `MaxAuthTries` | `sshd_max_auth_tries` : 3 |
| `LoginGraceTime` | 30 |
| `ClientAliveInterval`, `ClientAliveCountMax` | 300, 2 |

| Variable | Défaut |
| --- | --- |
| `sshd_allow_users` | `[ansible_user]` |
| `sshd_max_auth_tries` | 3 |
| `sshd_config_file` | `/etc/ssh/sshd_config.d/10-host.conf` |

**Appliquer** : `scripts/ansible-spoke site --diff --tags sshd`.

**Vérifier** : `sudo sshd -T | grep -E 'passwordauth|permitroot|authenticationmethods|allowusers'`.

**Pièges** :

- `MaxAuthTries 3` : un agent qui propose plusieurs clés épuise les essais.
  Ansible force la seule clé `SSH_KEY_PATH` (`IdentitiesOnly`) ; pour un `ssh`
  manuel, faire de même si l'agent porte plusieurs clés.
- `AllowTcpForwarding no` : pas de tunnel SSH ni de rebond par la machine.
- Les clés autorisées ne sont posées que par cloud-init : aucun rôle ne gère
  `authorized_keys` aujourd'hui. Une clé ajoutée à l'inventaire n'atteint pas
  une instance existante.

## Console série

Le compte d'administration a un mot de passe, rangé dans KeePass
(`JOLLYPIXEL/DEV/VPS/OS/admin`). Il ne sert qu'à la console série du
fournisseur, quand SSH ne répond plus : sshd refuse toute authentification
par mot de passe. Il est posé deux fois, à partir de la même entrée KeePass :

- par **cloud-init** au premier démarrage d'une instance neuve, pour que
  l'accès de secours existe avant le premier passage d'Ansible.
  `scripts/tofu-spoke` n'en transmet que l'empreinte, qui se retrouve dans les
  données de démarrage de l'instance et dans le state ;
- par le rôle **console** ensuite, qui le tient à jour.

Pour le changer : remplacer la valeur dans KeePass (`kp edit -p`), puis
`scripts/ansible-spoke site --tags console`. Dans la console, se connecter
avec le compte d'administration ; `sudo` y fonctionne sans mot de passe.

## Rôle `console`

**Données** : `ADMIN_CONSOLE_PASSWORD` de l'environnement, chargé depuis
KeePass par le `.env` et laissé en place par `scripts/ansible-spoke`.

| Variable | Défaut |
| --- | --- |
| `console_user` | `ansible_user` |
| `console_password` | `ADMIN_CONSOLE_PASSWORD` de l'environnement |
| `console_serial_unit` | `serial-getty@ttyS0.service` |

**Ce qu'il fait** (toutes les tâches liées au mot de passe sont en `no_log`) :

1. exige un mot de passe d'au moins 16 caractères ;
2. lit l'empreinte en place (`getent shadow`) ;
3. calcule l'empreinte attendue (`openssl passwd -6`, mot de passe sur
   l'entrée standard) en **reprenant le sel de l'empreinte en place** : même
   mot de passe, même empreinte, aucun changement signalé ;
4. ne pose la nouvelle empreinte (`chpasswd -e`, par l'entrée standard) que
   si elle diffère ;
5. active la console série `serial-getty@ttyS0`.

**Appliquer** : `scripts/ansible-spoke site --diff --tags console`.

**Vérifier** : `systemctl status serial-getty@ttyS0` ; l'essai réel se fait
depuis la console série de la console Scaleway.
