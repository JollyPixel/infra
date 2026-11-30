# infra — infrastructure JollyPixel

Infrastructure du VPS de développement JollyPixel, décrite en code : OpenTofu
crée les ressources Scaleway, Ansible configure les machines. Ce fichier est
la référence des humains et des agents IA qui reprennent le travail.

`CLAUDE.md`, `GEMINI.md`, `.cursorrules`, `.windsurfrules` et
`.github/copilot-instructions.md` sont des liens symboliques vers ce fichier :
on ne modifie que `AGENTS.md`.

## Ce que le dépôt déploie

| Élément | Description |
| --- | --- |
| Projet Scaleway | un projet nommé `<CLIENT>-<ENV>-<PROJET>` |
| Clé API du projet | une application IAM `<projet>.opentofu`, droits limités au projet |
| Clés SSH | celles des administrateurs, enregistrées dans le projet |
| IP flexibles | des blocs IPv6 /64, commandés indépendamment des instances ; **aucune IPv4** aujourd'hui |
| Adresses dédiées | des adresses prises dans un bloc, une par usage |
| DNS | un enregistrement AAAA par adresse dédiée, dans une zone du projet DNS commun |
| Instances | sans VPC ; SSH par clé uniquement sur le compte d'administration, root interdit |

**Les valeurs réelles sont confidentielles** : noms, domaines, clés et adresses
ne sont que dans `configuration.tfvars.json`, qui n'est pas versionné. Le code
et cette documentation n'en portent aucune.

## Structure

| Chemin | Rôle |
| --- | --- |
| `configuration.tfvars.json` | inventaire : la seule donnée de l'infrastructure ; **local au poste, jamais versionné** |
| `configuration.tfvars.json.example` | modèle de l'inventaire, sans valeur réelle |
| `terraform/` | code OpenTofu (racine à plat, sans module) |
| `terraform/cloud-init/template.minimal.yaml` | premier démarrage : compte d'administration, clés, `sshd` durci |
| `ansible/` | configuration des machines : un rôle par couche, inventaire lu dans la sortie OpenTofu |
| `scripts/tofu-spoke` | wrapper : charge le `.env`, passe l'inventaire et les clés à `tofu` |
| `scripts/ansible-spoke` | wrapper : charge le `.env`, joue un playbook sur les instances |
| `scripts/kp-project-key` | range dans KeePass la clé API du projet créée par OpenTofu |
| `docs/` | documentation : [poste WSL](docs/POSTE.md), [KeePass](docs/KEEPASS.md), [exploitation](docs/EXPLOITATION.md) |
| `.env.example` | modèle du `.env` local |

## Mécanique

1. `kp-unlock` déverrouille la base KeePass pour la session (une fois par démarrage de WSL).
   Pour Ansible, le tunnel WireGuard d'administration doit aussi être actif sur le poste.
2. `scripts/tofu-spoke <commande>` source le `.env`. Celui-ci ne contient aucun
   secret : un seul `eval "$(kp-env …)"` lit les valeurs dans KeePass, et une
   garde interrompt le chargement si la base est verrouillée.
3. Le wrapper transmet **deux clés Scaleway** à OpenTofu par variables
   éphémères (ni plan, ni state), puis retire les `SCW_*` de l'environnement :
   - clé du **projet** : provider `scaleway`, pour les clés SSH, IP, security
     groups et instances ;
   - clé d'**organisation** : provider `scaleway.organization`, pour le projet,
     son application IAM, sa politique et sa clé API, et pour les
     enregistrements DNS (la zone est dans le projet `default`, commun).
4. `tofu` s'exécute dans `terraform/` avec l'inventaire en `-var-file`.

Le provider Scaleway fait primer l'environnement sur son bloc de
configuration : ne jamais lancer `tofu` avec des `SCW_*` exportées, la mauvaise
clé servirait. Toujours passer par `scripts/tofu-spoke`.

## Commandes

```bash
kp-unlock
scripts/tofu-spoke init
scripts/tofu-spoke plan -out=infra.tfplan
scripts/tofu-spoke apply infra.tfplan
scripts/tofu-spoke output hosts
scripts/ansible-spoke inventory --graph
scripts/ansible-spoke site --check --diff
scripts/ansible-spoke site --diff [--tags <rôle>]
```

Contrôles avant tout commit : `tofu -chdir=terraform fmt -check -recursive`,
`scripts/tofu-spoke validate`, `scripts/tofu-spoke plan`, `ansible-lint`, et
`scripts/ansible-spoke site` joué deux fois (le second passage ne change rien).

## Ansible

L'inventaire est dynamique : `ansible/inventory/tofu_state.py` lit la sortie
`ansible_inventory` d'OpenTofu dans le state local. Rien n'est écrit sur le
disque, et toute donnée d'un rôle vient de l'inventaire confidentiel. **Après
une modification de l'inventaire, `scripts/tofu-spoke apply` d'abord** (même
sans ressource à changer) : c'est lui qui met la sortie à jour.

Un rôle par couche, joués dans cet ordre par `ansible/site.yml` :

| Rôle | Couche |
| --- | --- |
| `network` | adresses dédiées des blocs IPv6 sur l'interface publique |
| `sshd` | sshd durci, clé uniquement |
| `console` | mot de passe du compte d'administration, pour la console série du fournisseur |
| `hardening` | noyau, modules, images mémoire, mises à jour de sécurité, audit |
| `apparmor` | socle AppArmor et mode des profils de service (`complain` par défaut) |
| `clamav` | antivirus : signatures à jour, analyse planifiée, sans démon résident |
| `wireguard` | tunnel d'administration |
| `firewall` | pare-feu nftables de l'OS |
| `caddy` | reverse proxy HTTPS, certificats, profil AppArmor |
| `nvm` | Node.js par nvm, sous un compte sans privilège |

Conventions des rôles :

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

## Règles

- **Le dépôt est public.** Aucun secret, aucun state, aucun plan, aucun `.env`,
  et **aucune valeur de l'inventaire** : ni nom de projet ou de machine, ni
  domaine, ni clé SSH, ni adresse IP, ni courriel, dans le code, la
  documentation, les messages de commit ou les pull requests. Le secret
  scanning et la push protection de GitHub sont actifs.
- **L'inventaire est confidentiel** (`configuration.tfvars.json`, droits 600,
  ignoré par git). Seul son modèle `.example` est versionné ; une nouvelle clé
  d'inventaire s'ajoute aux deux.
- **Un secret ne va que dans KeePass**, et se passe par l'entrée standard,
  jamais en argument de commande. Ne jamais l'afficher : ni `env`, ni `set`,
  ni `tofu output project_credentials`.
- **Le state est local** (`terraform/terraform.tfstate`, droits 600, ignoré par
  git) et contient la clé secrète du projet. Comme l'inventaire, il n'existe
  que sur le poste qui a déployé : voir [docs/EXPLOITATION.md](docs/EXPLOITATION.md) avant de
  reprendre le travail depuis un autre poste.
- **OpenTofu seulement** (>= 1.12) : le CLI HashiCorp Terraform est refusé par
  `terraform/opentofu_required.tf`.
- **Toute évolution passe par l'inventaire** ; on ne modifie le code que pour
  ajouter une capacité.
- **Accès de secours.** Le compte d'administration a un mot de passe, valable
  sur la console série du fournisseur seulement (sshd le refuse). cloud-init
  le pose au premier démarrage, le rôle `console` le tient à jour.
- **cloud-init n'agit qu'au premier démarrage.** Une modification du modèle ne
  touche pas une instance existante (`ignore_changes`) ; la réappliquer impose
  de remplacer l'instance.
- **Le projet Scaleway est protégé** (`prevent_destroy`) : un `destroy` complet
  échoue volontairement.
- **Un `apply`, un `push` ou une modification du compte GitHub ou Scaleway se
  valide d'abord avec l'utilisateur.**
- Commits signés par SSH, sur une branche ; pas de push direct sur `main`.

## Points connus

- **IPv6 seul.** Le poste doit avoir une connectivité IPv6 jusque dans WSL
  ([docs/POSTE.md](docs/POSTE.md)). La machine ne joint aucun service en IPv4
  seul, dont `github.com`.
- **DNS.** La zone du domaine public vit dans un projet Scaleway commun à
  plusieurs projets (`dns.project`). Ce dépôt n'y gère que ses propres
  enregistrements, jamais la zone.
- **Adresses dédiées.** OpenTofu calcule les adresses et crée le DNS ; le rôle
  `network` les pose sur la machine. Une instance neuve ne répond donc sur ses
  noms DNS qu'après un premier passage d'Ansible.
- **Ports.** Le security group filtre par port et par source ; le pare-feu de
  l'OS ajoute l'adresse de destination (`address_role` d'une règle). Les deux
  viennent des mêmes `inbound_rules` de l'inventaire.
- **HTTP n'est pas exposé.** Caddy obtient ses certificats par le port 443
  (défi TLS-ALPN-01) : pas de port 80, pas de redirection HTTP vers HTTPS.
- **AppArmor est en apprentissage** pour les profils de service : rien n'est
  bloqué. Passer `apparmor_mode` à `enforce` se décide après lecture du
  journal d'audit.
- **Tunnel d'administration.** Le pare-feu n'y accepte que les flux de la
  cible : SSH, SNMP, RDP, HTTP, HTTPS. Plusieurs sont ouverts avant que le
  service existe.
- **SSH n'est joignable que par le tunnel** quand `ssh_sources` est vide :
  le security group et le pare-feu de l'OS ferment alors le port 22 public,
  et Ansible joint la machine par son adresse dans le tunnel (`ansible_host`).
  **Activer le tunnel WireGuard sur le poste avant `scripts/ansible-spoke`** ;
  `SSH_ACCESS` du `.env` déclare le chemin. Une machine neuve se configure
  d'abord par son adresse publique (`ssh_sources` non vide, `SSH_ACCESS=public`).
  Si le tunnel ne répond plus, il reste la console série du fournisseur.
- **IP flexibles.** Elles sont commandées indépendamment des instances et
  protégées contre la suppression : remplacer une instance garde son IP.
- **Domaines interne et externe** (`domains.intranet`, `domains.extranet`) :
  réservés à un usage futur. En attendant, les administrateurs ajoutent à leur
  fichier hosts les lignes de `scripts/tofu-spoke output hosts`.
- **Renouvellement des secrets** (clé d'organisation, jeton GitHub) : prévu à
  la livraison, pas pendant le build.
