# Ansible : fonctionnement

Ansible prend la main sur l'OS après cloud-init. Un rôle par couche, joués
dans l'ordre par `ansible/site.yml` ; toute donnée vient de l'inventaire
confidentiel, par la sortie `ansible_inventory` d'OpenTofu.

## Commandes

```bash
scripts/tofu-spoke apply                     # après toute modification de l'inventaire
scripts/ansible-spoke inventory --graph      # hôtes vus par Ansible
scripts/ansible-spoke site --check --diff    # simulation
scripts/ansible-spoke site --diff            # application
scripts/ansible-spoke site --diff --tags <rôle>[,<rôle>]
scripts/ansible-spoke site --diff --limit <instance>
```

Le contrôle d'idempotence avant un commit consiste à jouer `site` deux fois :
le second passage ne doit rien changer. `ansible-lint` fait partie des
contrôles.

## Inventaire dynamique

`ansible/inventory/tofu_state.py` lance `tofu output -json ansible_inventory`
dans `terraform/` et le présente au format d'Ansible : un groupe
`scaleway_instances` qui contient toutes les instances, et les variables
communes dans `all`. La lecture du state local ne demande aucune clé
Scaleway ; rien n'est écrit sur le disque.

**Après une modification de l'inventaire, `scripts/tofu-spoke apply`
d'abord**, même sans ressource à changer : c'est lui qui met la sortie à jour.

### Variables communes

| Variable | Contenu |
| --- | --- |
| `ansible_user` | `admin_user.name` |
| `domains` | les quatre domaines de l'inventaire |

`ansible/inventory/group_vars/all.yml` ajoute la connexion :

| Variable | Valeur |
| --- | --- |
| `ansible_ssh_private_key_file` | `SSH_KEY_PATH` du `.env` |
| `ansible_ssh_common_args` | `IdentitiesOnly=yes` (sshd n'accepte que trois essais) et `StrictHostKeyChecking` depuis `SSH_STRICT_HOST_KEY_CHECKING`, défaut `accept-new` |
| `ansible_python_interpreter` | `auto_silent` |

### Variables d'hôte

| Variable | Contenu |
| --- | --- |
| `ansible_host` | adresse de connexion : adresse du tunnel (`<préfixe>::1`) si `ssh_sources` est vide et `vars.wireguard.network` déclaré, sinon première adresse publique de l'instance |
| `role`, `zone` | rôle et zone de l'instance |
| `public_ips` | blocs attachés : `role`, `type`, `address`, `prefix` |
| `network_addresses` | adresses dédiées : `role`, `ip_role`, `address`, `prefix_length`, `cidr`, `fqdn`, `comment` |
| `network_address` | les mêmes, par rôle : `network_address.<RÔLE>.address`, `.cidr`, `.fqdn` |
| `firewall_ssh_sources` | `ssh_sources` de l'instance |
| `firewall_inbound_rules` | `inbound_rules`, avec `address` (adresse de destination) résolue depuis `address_role` |
| `services` | `vars` de l'instance, telles quelles |

## Le wrapper `scripts/ansible-spoke`

```bash
scripts/ansible-spoke <playbook> [arguments ansible-playbook...]
scripts/ansible-spoke inventory [arguments ansible-inventory...]
```

`<playbook>` est un nom de `ansible/` (`site`) ou un chemin.

1. Vérifie la présence du `.env` et du state, charge le `.env`.
2. Exige `SSH_KEY_PATH` (fichier existant) et un agent SSH non vide
   (`kp-unlock`).
3. Retire les clés Scaleway, `GITHUB_TOKEN` et `SSH_KEY_PASSPHRASE` ; garde
   `ADMIN_CONSOLE_PASSWORD`, lu par le rôle `console`, et
   `APP_MASTER_PASSWORD`, lu par le rôle `runner`.
4. Configure Ansible par l'environnement, sans `ansible.cfg` (ignoré dans un
   dossier accessible en écriture à tous, comme `/mnt/c` sous WSL) :
   `ANSIBLE_ROLES_PATH`, pipelining actif, avertissement d'inventaire coupé.
5. Pour un playbook : teste, pour **chaque** hôte de l'inventaire, que le
   port 22 de `ansible_host` répond en 5 secondes. Sinon il s'arrête, avec un
   message qui dépend de `SSH_ACCESS` (`tunnel` : activer le tunnel ;
   `public` : SSH public fermé ?). Ce test ignore `--limit`.
6. Lance `ansible-playbook` ou `ansible-inventory` sur `ansible/inventory`.

## Ordre des rôles

Avant tout rôle, deux pré-tâches marquées `always` : le rôle
`cloud_init_wait`, puis la collecte des faits (sous-ensembles `min` et
`network`).

| # | Rôle | Couche | Documentation |
| --- | --- | --- | --- |
| — | `cloud_init_wait` | attente de la connexion SSH (300 s) et de la fin de cloud-init | ci-dessous |
| 1 | `network` | adresses dédiées des blocs IPv6 sur l'interface publique | [../reseau/adresses-dns.md](../reseau/adresses-dns.md) |
| 2 | `network_nat64` | accès aux services sans IPv6 par un DNS64/NAT64 public, pour les domaines listés | [../reseau/nat64.md](../reseau/nat64.md) |
| 3 | `sshd` | sshd durci, clé uniquement | [../systeme/ssh-console.md](../systeme/ssh-console.md) |
| 4 | `console` | mot de passe du compte d'administration, pour la console série | [../systeme/ssh-console.md](../systeme/ssh-console.md#console-série) |
| 5 | `tools` | outils de base : diagnostic réseau et système, transfert, édition | [../systeme/outils.md](../systeme/outils.md) |
| 6 | `hardening` | noyau, modules, limites, audit, sessions, bannières, droits, clavier, fuseau, mises à jour de sécurité | [../systeme/durcissement.md](../systeme/durcissement.md) |
| 7 | `swap` | espace d'échange en fichier sur le disque local, `vm.swappiness` | [../systeme/swap.md](../systeme/swap.md) |
| 8 | `auto_update` | mise à jour complète de l'OS le dimanche à 05:00 (Paris), puis redémarrage | [../systeme/mises-a-jour.md](../systeme/mises-a-jour.md) |
| 9 | `journald` | journal systemd persistant et borné | [../systeme/journaux.md](../systeme/journaux.md) |
| 10 | `logrotate` | rotation des journaux texte : taille maximale, passage horaire, zstd | [../systeme/journaux.md](../systeme/journaux.md#rotation-des-journaux-texte--rôle-logrotate) |
| 11 | `apparmor` | socle AppArmor et mode des profils de service | [../systeme/apparmor.md](../systeme/apparmor.md) |
| 12 | `clamav` | antivirus à la demande, analyse planifiée | [../systeme/antivirus.md](../systeme/antivirus.md) |
| 13 | `wireguard` | tunnel d'administration (seulement si l'instance déclare `vars.wireguard`) | [../reseau/wireguard.md](../reseau/wireguard.md) |
| 14 | `firewall` | pare-feu nftables de l'OS (après `wireguard`, dont il connaît l'interface) | [../reseau/pare-feu.md](../reseau/pare-feu.md) |
| 15 | `caddy` | reverse proxy HTTPS (dépôt de l'éditeur), certificats, page de maintenance, profil AppArmor | [../services/caddy.md](../services/caddy.md) |
| 16 | `nvm` | Node.js par nvm, sous un compte sans privilège ; mise à jour le dimanche à 04:30, services arrêtés | [../services/nodejs.md](../services/nodejs.md) |
| 17 | `runner` | déploiement tiré de l'application : construction et bascule à chaque démarrage de l'OS ou à la demande (seulement si l'instance déclare `vars.runner`) | [../services/runner.md](../services/runner.md) |

Chaque rôle a un tag de son nom. Le playbook s'exécute avec `become: true`.

### `cloud_init_wait`

Sur une instance neuve, attend que SSH réponde (`wait_for_connection`,
300 secondes au plus), puis `cloud-init status --wait`. Les codes de retour 0
et 2 (terminé avec avertissements, « degraded ») sont acceptés. Sans effet
sur une instance déjà démarrée ; exécuté aussi en mode `--check`.

## Conventions des rôles

- **Le profil AppArmor d'un service vit dans le rôle du service**
  (`templates/apparmor.j2`), qui le pose par `apparmor` / `tasks_from: profile`
  avant de démarrer le service. Le rôle `apparmor` ne connaît aucun service.
- **Ansible ne fixe que ce qui ne se met pas à jour seul.** Les paquets suivent
  les mises à jour de sécurité de l'OS ; pour Node.js, seule la version
  majeure est écrite (`nvm_node_major`), les versions mineures sont tenues par
  une tâche planifiée sur la machine.
- **Un fichier de configuration est contrôlé avant d'être posé** (`validate`),
  et un rôle qui peut couper l'accès garde toujours SSH ouvert.
- **Aucun secret dans un fichier, un argument ou un journal** : entrée
  standard et `no_log`.
- **Un rôle de service qui écrit son propre journal texte pose sa règle de
  rotation** dans `/etc/logrotate.d` ; les règles communes du rôle `logrotate`
  s'y ajoutent.
- **Données des services sous `services`** : un rôle lit `services.<service>`
  (issu de `vars` de l'instance) et n'a pas d'autre source de données
  d'inventaire.

## Mode simulation

`--check --diff` montre les fichiers qui changeraient. Plusieurs tâches sont
sautées en simulation (démarrage de services, chargement de profils,
contrôles d'adresses) : une simulation propre ne garantit pas que
l'application réussira.

## Pièges connus

- Un hôte injoignable arrête `scripts/ansible-spoke` avant Ansible, même avec
  `--limit` sur un autre hôte.
- Les rôles `wireguard` et `caddy` exigent que l'adresse désignée par
  `address_role` porte un nom DNS (`fqdn`) ; `wireguard` exige
  `services.wireguard.network` ; il n'est joué que si l'instance déclare
  `vars.wireguard`.
- Le rôle `network_nat64` termine par une requête HTTPS vers un service sans
  IPv6 (`network_nat64_check_host`) : une panne du service NAT64 public fait
  échouer un passage complet de `site` ([../reseau/nat64.md](../reseau/nat64.md)).
- Un passage complet de `site` échoue si `ADMIN_CONSOLE_PASSWORD` manque ou
  compte moins de 16 caractères (rôle `console`) ; avec `--tags` sur d'autres
  rôles, ce contrôle n'est pas joué.
- De même, le rôle `runner` s'arrête si une variable désignée par
  `vars.runner.secrets` manque dans l'environnement du poste ou compte moins
  de 16 caractères ([../services/runner.md](../services/runner.md#secrets)).
- Le rôle `runner` ne construit rien : sur une instance neuve, l'application
  ne tourne qu'après un premier `sudo systemctl start <application>-deploy`
  sur la machine.
