# L'inventaire `configuration.tfvars.json`

L'inventaire est la seule donnée de l'infrastructure : OpenTofu le lit en
`-var-file`, et Ansible en reçoit la part utile par la sortie
`ansible_inventory`. Il est **confidentiel** : local au poste, droits 600,
ignoré par git. Seul son modèle `configuration.tfvars.json.example` est
versionné ; une nouvelle clé s'ajoute aux deux.

Les types, valeurs par défaut et contrôles ci-dessous viennent de
`terraform/variables.tf`. Toute erreur relevée par une validation fait
échouer `plan`.

## Identité et projet

| Clé | Type | Défaut | Rôle |
| --- | --- | --- | --- |
| `client`, `environment`, `application` | texte | — | identité ; majuscules et chiffres seulement ; deviennent des tags |
| `project.name` | texte | `<client>-<environment>-<application>` | nom du projet Scaleway |
| `project.description` | texte | vide | description du projet |
| `project.iam.permission_sets` | liste | `InstancesFullAccess`, `SSHKeysFullAccess` | droits de la clé du projet, limités au projet ; le modèle ajoute `IPAMFullAccess` et `BlockStorageFullAccess` |
| `tags` | dictionnaire | vide | tags ajoutés à toutes les ressources |
| `region.code`, `region.zones` | texte, liste | — | région et zones ; la première zone est la zone par défaut, toutes doivent appartenir à la région |

## Domaines et DNS

| Clé | Usage dans le code |
| --- | --- |
| `domains.internet` | domaine public : zone par défaut des enregistrements AAAA |
| `domains.intranet` | domaine interne : FQDN de la machine posé par cloud-init (`<instance>.<domaine interne>`) |
| `domains.extranet` | domaine externe : noms des lignes de la sortie `hosts` (`<instance>.<domaine externe>`) |
| `domains.technical` | domaine technique : déclaré, utilisé nulle part aujourd'hui |
| `dns.project` | nom du projet Scaleway qui porte les zones ; défaut `default`, commun à plusieurs projets |

Les quatre domaines sont aussi transmis à Ansible (variable commune `domains`).

## Compte d'administration et clés SSH

| Clé | Rôle |
| --- | --- |
| `admin_user.name` | compte créé par cloud-init ; seul compte autorisé par sshd ; `ansible_user` d'Ansible |
| `admin_user.gecos` | libellé du compte |
| `scaleway_iam_ssh_keys[]` | une entrée par administrateur : `role` (unique), `name` (sans courriel), `public_key` |

`public_key` doit être une clé ECDSA (P-256, P-384, P-521), Ed25519 ou une clé
de sécurité matérielle `sk-…`, au format « type base64 » **sans commentaire** :
le dépôt étant public, un commentaire porterait souvent une adresse de
courriel.

L'empreinte du mot de passe de console (`admin_password_hash`) n'est pas dans
l'inventaire : `scripts/tofu-spoke` la calcule depuis KeePass.

## IP flexibles : `scaleway_public_ips[]`

| Clé | Défaut | Rôle |
| --- | --- | --- |
| `role` | — | nom de l'IP, unique ; désigné par `public_ip_roles` d'une instance |
| `type` | `routed_ipv6` | `routed_ipv6` (bloc /64) ou `routed_ipv4` |
| `zone` | zone par défaut | zone de l'IP |
| `id` | — | reprise d'une IP existante (`<zone>/<uuid>` ou `<uuid>`) : lue, jamais créée ni supprimée |
| `addresses[]` | vide | adresses dédiées du bloc ; seulement pour `routed_ipv6` |
| `addresses[].role` | — | nom de l'adresse, unique dans le bloc ; désigné par `address_role` |
| `addresses[].host` | — | rang de l'adresse dans le bloc, entier de 1 à 65535, unique dans le bloc |
| `addresses[].comment` | vide | usage |
| `addresses[].dns.name` | — | nom dans la zone |
| `addresses[].dns.zone` | `domains.internet` | zone DNS |
| `addresses[].dns.ttl` | 300 | durée de vie de l'enregistrement |

Le rang 0 est exclu (adresse du bloc lui-même, anycast des routeurs) ; au-delà
de 65535 l'adresse sortirait du dernier groupe, où l'adresse automatique de
l'instance ne se trouve jamais. Voir [../reseau/adresses-dns.md](../reseau/adresses-dns.md).

## Instances : `scaleway_instances[]`

| Clé | Défaut | Rôle |
| --- | --- | --- |
| `role` | — | nom de l'instance dans le code, unique |
| `name` | — | nom de la machine (nom d'hôte, nom d'hôte Ansible, lignes `hosts`) |
| `type` | — | gamme Scaleway (le modèle donne `DEV1-S`) |
| `image` | — | label de la marketplace Scaleway (le modèle donne une image Ubuntu) |
| `zone` | zone par défaut | zone |
| `public_ip_roles` | vide | IP flexibles attachées ; chaque rôle doit exister dans `scaleway_public_ips` |
| `ssh_sources` | `["::/0"]` | plages autorisées sur le port 22 ; **liste vide : SSH public fermé**, accès par le tunnel |
| `inbound_rules[]` | vide | autres ports ouverts en entrée |
| `vars` | `{}` | variables transmises telles quelles à Ansible (`services`) |
| `root_volume.volume_type` | `l_ssd` | type du disque racine |
| `root_volume.size_in_gb` | 20 | taille du disque racine |
| `protected` | `false` | protection de Scaleway contre la suppression |

### `inbound_rules[]`

| Clé | Défaut | Rôle |
| --- | --- | --- |
| `protocol` | — | `TCP` ou `UDP` |
| `port` | — | un port de 1 à 65535, **jamais 22** (le port SSH se règle par `ssh_sources`) |
| `sources` | `["::/0"]` | plages autorisées |
| `address_role` | — | adresse dédiée à laquelle le port est réservé ; appliqué par le pare-feu de l'OS seulement |
| `comment` | vide | libellé, repris dans le pare-feu de l'OS |

La même règle alimente le security group (source et port) et le pare-feu de
l'OS (source, port et adresse de destination) :
[../reseau/pare-feu.md](../reseau/pare-feu.md).

### `vars` : données des services

`vars` n'a pas de schéma côté OpenTofu (`any`) ; ses clés sont lues par les
rôles Ansible sous le nom `services`. Une seule est lue par OpenTofu :
`vars.wireguard.network`, qui détermine l'adresse de connexion d'Ansible et
les lignes de la sortie `hosts`.

| Clé | Lue par | Rôle |
| --- | --- | --- |
| `wireguard.address_role` | `wireguard` | adresse dédiée du point d'accès (doit porter un nom DNS) |
| `wireguard.port` | `wireguard` | port d'écoute ; défaut 51820 |
| `wireguard.network` | OpenTofu, `wireguard` | réseau du tunnel, forme `<préfixe>::/<longueur>` ; la machine y prend `<préfixe>::1` |
| `wireguard.peers[]` | `wireguard` | pairs : `name`, `public_key`, `address` |
| `wireguard.flows[]` | `firewall` | flux acceptés par le tunnel (`name`, `protocol`, `port`) ; remplace la liste par défaut |
| `caddy.sites[]` | `caddy` | sites : `address_role` (doit porter un nom DNS) ; `upstream` (`hôte:port`), absent ou vide : page de maintenance seule ; `stream_close_delay` (facultatif, par exemple `5m`) : délai laissé aux connexions longues quand Caddy recharge sa configuration ; `response_timeout` (facultatif) : délai d'attente du début de la réponse de l'upstream, à la place du défaut du rôle (60 s) ; `gate` (facultatif, `true`) : page de garde pour les navigateurs sans session |
| `nvm.services[]` | `nvm` | unités systemd qui utilisent Node.js : arrêtées avant la mise à jour du dimanche à 04:30, relancées par le redémarrage qui suit (ou à 06:00) ; liste vide : aucun service. Le modèle y déclare `<application>.service`, le service posé par `runner` |
| `runner.name` | `runner` | nom de l'application : service, comptes, dossiers ; minuscules, chiffres et tirets ; obligatoire |
| `runner.repository` | `runner` | URL de clonage du dépôt de code, `https://` (dépôt public) ; obligatoire |
| `runner.branch` | `runner` | branche déployée ; défaut `main` |
| `runner.build[]` | `runner` | commandes de construction, jouées dans l'ordre dans la version |
| `runner.workdir` | `runner` | dossier de travail du service, relatif à la version ; défaut `.` |
| `runner.start` | `runner` | arguments passés à Node.js pour démarrer le service ; obligatoire |
| `runner.environment` | `runner` | variables d'environnement non secrètes du service ; le modèle y met l'adresse d'écoute (`HOST`, `PORT`), qui doit correspondre à l'`upstream` du site Caddy |
| `runner.secrets` | `runner` | variables secrètes du service : nom de la variable dans le service → **nom** d'une variable du `.env` du poste (lue dans KeePass), jamais la valeur |
| `runner.data_dirs[]` | `runner` | dossiers de données, relatifs à `/var/lib/<application>` |

Détail : [../reseau/wireguard.md](../reseau/wireguard.md),
[../services/caddy.md](../services/caddy.md),
[../services/nodejs.md](../services/nodejs.md),
[../services/runner.md](../services/runner.md).

Sans `vars.runner`, le rôle `runner` n'est pas joué. Le modèle montre les
trois blocs qui se répondent pour publier l'application : l'adresse d'écoute
dans `runner.environment`, la même dans `caddy.sites[].upstream`, et
`<application>.service` dans `nvm.services`.

## Après une modification

```bash
scripts/tofu-spoke plan -out=infra.tfplan
scripts/tofu-spoke apply infra.tfplan     # même sans ressource à changer : met à jour ansible_inventory
scripts/ansible-spoke site --diff [--tags <rôle>]
```

Les cas courants (ajouter un administrateur, une adresse, un port, un pair)
sont décrits dans [../exploitation/modifications.md](../exploitation/modifications.md).
