# infra — infrastructure JollyPixel

Infrastructure du VPS de développement JollyPixel, décrite en code : OpenTofu
crée les ressources Scaleway, Ansible configurera les machines. Ce fichier est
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
| `ansible/` | configuration des machines (à venir) |
| `scripts/tofu-spoke` | wrapper : charge le `.env`, passe l'inventaire et les clés à `tofu` |
| `scripts/kp-project-key` | range dans KeePass la clé API du projet créée par OpenTofu |
| `docs/` | documentation : [poste WSL](docs/POSTE.md), [KeePass](docs/KEEPASS.md), [exploitation](docs/EXPLOITATION.md) |
| `.env.example` | modèle du `.env` local |

## Mécanique

1. `kp-unlock` déverrouille la base KeePass pour la session (une fois par démarrage de WSL).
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
scripts/tofu-spoke output -json ansible_inventory > ansible/inventory.json
```

Contrôles avant tout commit : `tofu -chdir=terraform fmt -check -recursive`,
`scripts/tofu-spoke validate`, `scripts/tofu-spoke plan`.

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
- **Adresses dédiées.** OpenTofu calcule les adresses et crée le DNS, mais ne
  les pose pas sur la machine : c'est le rôle d'Ansible, à partir de
  `network_addresses` dans la sortie `ansible_inventory`. Tant que ce n'est pas
  fait, les noms DNS désignent des adresses qui ne répondent pas.
- **IP flexibles.** Elles sont commandées indépendamment des instances et
  protégées contre la suppression : remplacer une instance garde son IP.
- **Domaines interne et externe** (`domains.intranet`, `domains.extranet`) :
  réservés à un usage futur. En attendant, les administrateurs ajoutent à leur
  fichier hosts les lignes de `scripts/tofu-spoke output hosts`.
- **Renouvellement des secrets** (clé d'organisation, jeton GitHub) : prévu à
  la livraison, pas pendant le build.
