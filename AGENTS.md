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
| DNS | un enregistrement AAAA par adresse dédiée, et les enregistrements déclarés dans `dns.records` (courriel, site externe), dans une zone du projet DNS commun |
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
| `scripts/legal-pdf` | produit les documents légaux (PDF) à partir des modèles et de `legal/identity.json` |
| `legal/` | modèles des conditions d'utilisation et de la politique de confidentialité ; `identity.json` et `build/` sont **locaux au poste, jamais versionnés** |
| `docs/` | documentation détaillée, rangée par thème ; sommaire : [docs/README.md](docs/README.md) |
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
5. `scripts/ansible-spoke <playbook>` source le même `.env`, retire les clés
   Scaleway, vérifie que chaque machine répond sur le port 22, puis lance
   Ansible ; l'inventaire d'Ansible est lu dans la sortie `ansible_inventory`
   du state.

Vue d'ensemble : [docs/architecture.md](docs/architecture.md). Wrappers et
`.env` : [docs/deploiement/opentofu.md](docs/deploiement/opentofu.md),
[docs/deploiement/ansible.md](docs/deploiement/ansible.md),
[docs/secrets/env.md](docs/secrets/env.md).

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

Un rôle par couche, joués dans cet ordre par `ansible/site.yml`, après la
pré-tâche `cloud_init_wait` (fin de cloud-init sur une instance neuve). Chaque
rôle a un tag de son nom : `scripts/ansible-spoke site --diff --tags <rôle>`.

| Rôle | Couche | Détail |
| --- | --- | --- |
| `network` | adresses dédiées des blocs IPv6 sur l'interface publique | [réseau](docs/reseau/adresses-dns.md) |
| `network_nat64` | accès aux services sans IPv6 (dont `github.com`) par un DNS64/NAT64 public, pour les domaines listés | [NAT64](docs/reseau/nat64.md) |
| `sshd` | sshd durci, clé uniquement | [SSH et console](docs/systeme/ssh-console.md) |
| `console` | mot de passe du compte d'administration, pour la console série du fournisseur | [SSH et console](docs/systeme/ssh-console.md) |
| `tools` | outils de base : diagnostic réseau et système, transfert, édition ; aucune version fixée, pas de compilateur | [outils](docs/systeme/outils.md) |
| `hardening` | noyau, modules, limites et images mémoire, audit, sessions, bannières, droits, clavier, fuseau, mises à jour de sécurité | [durcissement](docs/systeme/durcissement.md) |
| `swap` | espace d'échange en fichier sur le disque local (pas de LVM), `vm.swappiness` | [swap](docs/systeme/swap.md) |
| `auto_update` | mise à jour complète de l'OS chaque dimanche à 05:00 (Europe/Paris), puis redémarrage | [mises à jour](docs/systeme/mises-a-jour.md) |
| `journald` | journal systemd persistant, compressé, borné en taille et en durée | [journaux](docs/systeme/journaux.md) |
| `logrotate` | rotation des journaux texte : taille maximale, passage horaire, compression zstd | [journaux](docs/systeme/journaux.md) |
| `apparmor` | socle AppArmor et mode des profils de service (`complain` par défaut) | [AppArmor](docs/systeme/apparmor.md) |
| `clamav` | antivirus : signatures à jour, analyse planifiée, sans démon résident | [antivirus](docs/systeme/antivirus.md) |
| `wireguard` | tunnel d'administration (si l'instance déclare `vars.wireguard`) | [WireGuard](docs/reseau/wireguard.md) |
| `firewall` | pare-feu nftables de l'OS | [pare-feu](docs/reseau/pare-feu.md) |
| `caddy` | reverse proxy HTTPS (dépôt de l'éditeur), certificats, page de maintenance (upstream arrêté, injoignable ou figé), documents légaux sous `/legal/`, profil AppArmor | [Caddy](docs/services/caddy.md) |
| `nvm` | Node.js par nvm, sous un compte sans privilège ; mise à jour le dimanche à 04:30, services Node.js arrêtés jusqu'au redémarrage de 05:00 | [Node.js](docs/services/nodejs.md) |
| `runner` | déploiement tiré de l'application : la machine clone, construit et bascule, à chaque démarrage de l'OS ou à la demande ; deux comptes sans privilège, service confiné (si l'instance déclare `vars.runner`) | [déploiement de l'application](docs/services/runner.md) |

Fonctionnement d'Ansible (inventaire, variables d'hôte, wrapper) :
[docs/deploiement/ansible.md](docs/deploiement/ansible.md).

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
- **Un rôle de service qui écrit son propre journal texte pose sa règle de
  rotation** dans `/etc/logrotate.d` ; les règles communes du rôle
  `logrotate` s'y ajoutent.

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
  que sur le poste qui a déployé : voir
  [docs/exploitation/state-et-reprise.md](docs/exploitation/state-et-reprise.md)
  avant de reprendre le travail depuis un autre poste.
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
- Commits signés par SSH. Un push sur `main` ne se fait qu'à la demande
  explicite de l'utilisateur.
- **Revue du diff final avant chaque push vers une pull request**, amend,
  correctif et force-push compris, une fois les contrôles passés, en deux
  temps :
  1. **Qualité du code**, selon
     https://github.com/cursor/plugins/blob/main/cursor-team-kit/skills/thermo-nuclear-code-quality-review/SKILL.md :
     chercher d'abord une réorganisation qui supprime des branches, des
     couches ou des enveloppes sans changer le comportement ; refuser les
     conditions ajoutées au cas par cas dans un flux existant, un fichier
     qui dépasse 1 000 lignes, une logique placée dans le mauvais rôle ou
     module, et le doublon d'un outil existant. Peu de remarques
     structurelles plutôt que beaucoup de détails.
  2. **Sécurité** : skill `security-review`, avec la méthode de
     https://github.com/cloudflare/security-audit-skill (principal, entrée,
     contrôle, frontière franchie, ressource ; chaque candidat vérifié à
     part).

  Les vrais problèmes se corrigent dans le même changement avant le push ;
  ceux qu'on écarte sont signalés, avec la raison.
- **Aucune mention d'outil ou de modèle d'IA** dans les messages de commit,
  les pull requests ni la documentation (pas de « généré par… », pas de
  co-auteur automatique).

## Points connus

- **IPv6 seul.** Le poste doit avoir une connectivité IPv6 jusque dans WSL
  ([docs/poste/wsl.md](docs/poste/wsl.md)). La machine joint les services
  sans IPv6, dont `github.com`, à travers un service DNS64/NAT64 public, pour
  les seuls domaines de `network_nat64_domains` ; tout autre service en IPv4
  seul lui reste injoignable. Ce service tiers gratuit voit la destination de
  ce trafic, sans pouvoir le lire ([docs/reseau/nat64.md](docs/reseau/nat64.md)).
- **DNS.** La zone du domaine public vit dans un projet Scaleway commun à
  plusieurs projets (`dns.project`). Ce dépôt n'y gère que ses propres
  enregistrements, jamais la zone.
- **Adresses dédiées.** OpenTofu calcule les adresses et crée le DNS ; le rôle
  `network` les pose sur la machine. Une instance neuve ne répond donc sur ses
  noms DNS qu'après un premier passage d'Ansible.
- **Ports.** Le security group filtre par port et par source ; le pare-feu de
  l'OS ajoute l'adresse de destination (`address_role` d'une règle). Les deux
  viennent des mêmes `inbound_rules` de l'inventaire.
- **Fenêtre de maintenance du dimanche** (heure de Paris) : à 04:30, la mise
  à jour de Node.js arrête les services Node.js (`vars.nvm.services`, où
  figure le service de l'application) sans les relancer ; à 05:00, la mise à
  jour de l'OS redémarre la machine, ils repartent, et l'application est
  reconstruite sur la dernière version de sa branche. Entre les deux, Caddy
  sert sa page de maintenance (503)
  ([docs/systeme/mises-a-jour.md](docs/systeme/mises-a-jour.md#calendrier-des-tâches-planifiées)).
- **Déploiement de l'application** (rôle `runner`) : tiré par la machine,
  sans agent, sans port ouvert ni secret dans le dépôt de code (dépôt public,
  cloné en HTTPS). Il se joue à chaque démarrage de l'OS, ou à la demande par
  `sudo systemctl start <application>-deploy` ; un commit précis se déploie
  par `sudo <application>-deploy <commit>`, jusqu'au déploiement suivant. Le
  minuteur est posé mais désactivé. **Le rôle ne construit rien** : une
  instance neuve demande un premier déploiement à la demande. La version
  précédente reste sur le disque pour un retour arrière
  ([docs/services/runner.md](docs/services/runner.md)).
- **Secrets de l'application** : `vars.runner.secrets` ne porte que des noms
  de variables du `.env` (lues dans KeePass, par exemple
  `APP_MASTER_PASSWORD`) ; le rôle refuse une valeur absente ou de moins de
  16 caractères, et le service ne démarre jamais sans son fichier
  d'environnement. `scripts/tofu-spoke` retire ces variables,
  `scripts/ansible-spoke` les garde.
- **Page de maintenance** : Caddy la sert pour un upstream arrêté,
  injoignable (3 s) ou figé (aucun début de réponse en 60 s) ; une erreur
  renvoyée par l'application elle-même est transmise telle quelle
  ([docs/services/caddy.md](docs/services/caddy.md#page-de-maintenance)).
- **Mémoire et disque.** La construction de l'application tourne à côté du
  service ; un fichier d'échange (rôle `swap`) évite qu'un pic fasse tuer un
  service. La machine n'a pas de LVM : tout, versions de l'application et
  fichier d'échange compris, tient sur la partition racine. Aucune
  sauvegarde des données de l'application.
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
  `SSH_ACCESS` du `.env` déclare le chemin attendu (il oriente le diagnostic
  du wrapper ; l'adresse jointe vient de l'inventaire). Une machine neuve se
  configure d'abord par son adresse publique (`ssh_sources` non vide,
  `SSH_ACCESS=public`). Si le tunnel ne répond plus, il reste la console
  série du fournisseur ([docs/reseau/wireguard.md](docs/reseau/wireguard.md),
  [docs/poste/acces.md](docs/poste/acces.md)).
- **IP flexibles.** Elles sont commandées indépendamment des instances et
  protégées contre la suppression : remplacer une instance garde son IP.
- **Domaines interne et externe** (`domains.intranet`, `domains.extranet`) :
  aucune zone DNS n'est gérée pour eux. Le domaine interne ne sert qu'au FQDN
  posé par cloud-init ; le domaine externe nomme les machines dans le fichier
  hosts des administrateurs, à partir des lignes de
  `scripts/tofu-spoke output hosts` ([docs/poste/acces.md](docs/poste/acces.md)).
  `domains.technical` n'est utilisé nulle part aujourd'hui.
- **Clés SSH d'une instance existante.** Seul cloud-init pose
  `authorized_keys` : aucun rôle Ansible ne le gère, et une clé ajoutée à
  l'inventaire n'atteint pas une machine déjà créée.
- **Journaux bornés.** Le journal systemd est limité en taille et en durée ;
  les journaux texte tournent dès qu'ils dépassent une taille maximale,
  logrotate passant toutes les heures ([docs/systeme/journaux.md](docs/systeme/journaux.md)).
- **Renouvellement des secrets** (clé d'organisation, jeton GitHub) : prévu à
  la livraison, pas pendant le build.
