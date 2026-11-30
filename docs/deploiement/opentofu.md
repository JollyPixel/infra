# OpenTofu : ressources Scaleway

OpenTofu crée tout ce qui vit chez Scaleway. Le code est dans `terraform/`
(racine à plat, sans module) ; la seule donnée est l'inventaire
`configuration.tfvars.json`, décrit clé par clé dans
[inventaire.md](inventaire.md).

## Fichiers

| Fichier | Contenu |
| --- | --- |
| `terraform/variables.tf` | variables de l'inventaire, valeurs par défaut et validations |
| `terraform/locals.tf` | calculs : nom du projet, tags, IP, adresses dédiées, enregistrements DNS, cloud-init par instance |
| `terraform/main.tf` | ressources |
| `terraform/outputs.tf` | sorties, dont l'inventaire d'Ansible |
| `terraform/providers.tf` | deux instances du provider Scaleway |
| `terraform/versions.tf` | provider `scaleway/scaleway` (>= 2.92.1, < 3.0.0), backend local |
| `terraform/opentofu_required.tf`, `opentofu_required_override.tofu` | refus du CLI HashiCorp Terraform, OpenTofu >= 1.12 exigé |
| `terraform/cloud-init/template.minimal.yaml` | premier démarrage des instances |
| `terraform/.terraform.lock.hcl` | versions verrouillées des providers (versionné) |
| `terraform/.tflint.hcl` | configuration de TFLint |

Le refus de Terraform repose sur deux fichiers : `opentofu_required.tf` exige
une version `>= 900.0.0`, impossible ; le fichier `.tofu`, que seul OpenTofu
lit, remplace cette contrainte par `>= 1.12`.

## Ressources

| Ressource | Provider | Rôle |
| --- | --- | --- |
| `scaleway_account_project.this` | organisation | le projet ; `prevent_destroy` |
| `scaleway_iam_application.project` | organisation | application IAM `<projet>.opentofu` |
| `scaleway_iam_policy.project` | organisation | ses droits : `project.iam.permission_sets`, limités au projet |
| `scaleway_iam_api_key.project` | organisation | clé API de l'application ; la clé secrète est écrite dans le state |
| `scaleway_iam_ssh_key.this` | projet | une clé SSH publique par administrateur, enregistrée dans le projet |
| `scaleway_instance_ip.this` | projet | IP flexibles créées ici ; `prevent_destroy` |
| `data.scaleway_instance_ip.external` | projet | IP existantes reprises par leur `id`, lues seulement |
| `data.scaleway_account_project.dns` | organisation | projet qui porte les zones DNS (`dns.project`) |
| `scaleway_domain_record.this` | organisation | un enregistrement AAAA par adresse dédiée qui porte `dns` |
| `scaleway_instance_security_group.this` | projet | un security group par instance |
| `scaleway_instance_server.this` | projet | les instances |

Toutes les ressources du projet portent les tags `client=`, `environment=`,
`application=`, `managed_by=terraform`, ceux de `tags` de l'inventaire, et
`role=<rôle>` pour les IP, security groups et instances.

### Security group

Un par instance : entrée refusée par défaut, sortie acceptée, mode `stateful`,
SMTP sortant bloqué (`enable_default_security`). Règles d'entrée, dans cet
ordre :

1. TCP 22 depuis chaque plage de `ssh_sources` (aucune si la liste est vide) ;
2. ICMP depuis `::/0` et `0.0.0.0/0` (indispensable en IPv6 : découverte du MTU) ;
3. chaque `inbound_rules`, une règle par source.

Le security group ne connaît pas l'adresse de destination : un port ouvert
l'est sur toutes les adresses de l'instance. La seconde barrière, sur la
machine, est décrite dans [../reseau/pare-feu.md](../reseau/pare-feu.md).

### Instances

- Aucune adresse dynamique (`enable_dynamic_ip = false`) : seules les IP
  flexibles de `public_ip_roles` sont attachées. Aucun VPC.
- Disque racine supprimé avec l'instance (`delete_on_termination`).
- `protected` : protection de Scaleway contre la suppression, désactivée par défaut.
- `ignore_changes = [image, user_data]` : l'image est un label mouvant
  (dernière version publiée) et cloud-init n'agit qu'au premier démarrage.
  Changer l'un ou l'autre ne touche pas une instance existante.
- L'instance est créée après les clés SSH du projet (`depends_on`).

## cloud-init

`terraform/cloud-init/template.minimal.yaml`, rendu par instance, ne fait que
le minimum ; tout le reste relève d'Ansible.

| Élément | Valeur |
| --- | --- |
| Compte par défaut | `admin_user.name`, libellé `admin_user.gecos`, groupe `adm`, `sudo` sans mot de passe, shell bash |
| Mot de passe | empreinte `admin_password_hash` si elle est fournie (accès par la console série), sinon compte verrouillé |
| Clés autorisées | toutes les clés de `scaleway_iam_ssh_keys`, suivies de leur `name` |
| Nom d'hôte | `name` de l'instance ; FQDN `<instance>.<domaine interne>` (`domains.intranet`) |
| Fuseau | `Europe/Paris` |
| SSH | `ssh_pwauth: false`, `disable_root: true`, fichier `/etc/ssh/sshd_config.d/10-host.conf` identique à celui du rôle `sshd`, contrôlé par `sshd -t` avant redémarrage |
| Noyau | `/etc/sysctl.d/90-host.conf` : ni routage, ni redirections ICMP |

Réappliquer cloud-init impose de remplacer l'instance
([../exploitation/modifications.md](../exploitation/modifications.md)).

## Deux identités Scaleway

| Provider | Clé | Variable OpenTofu |
| --- | --- | --- |
| `scaleway` (défaut) | clé du **projet** | `scaleway_project_credentials` |
| `scaleway.organization` | clé d'**organisation** | `scaleway_organization_credentials` |

Les deux variables sont `sensitive` et `ephemeral` : elles n'apparaissent ni
dans un plan ni dans le state. La région et la zone par défaut viennent de
`region` de l'inventaire. Au tout premier `apply`, la clé du projet n'existe
pas encore : les deux identités sont alors la clé d'organisation
([../exploitation/state-et-reprise.md](../exploitation/state-et-reprise.md#premier-déploiement-déjà-fait)).

## Sorties

| Sortie | Contenu |
| --- | --- |
| `project` | identifiant et nom du projet |
| `project_credentials` | clé API du projet ; **sensible**, lue par `scripts/kp-project-key` seulement, jamais à la main |
| `instances` | par rôle : identifiant, nom, zone, adresses publiques |
| `public_ips` | par rôle : identifiant, type, zone, adresse, bloc, adresses dédiées et noms DNS |
| `ansible_inventory` | inventaire d'Ansible ([ansible.md](ansible.md#variables-dhôte)) |
| `hosts` | lignes « adresse nom » pour le fichier hosts des administrateurs ([../poste/acces.md](../poste/acces.md#fichier-hosts--le-nom-du-domaine-externe)) |

## Le wrapper `scripts/tofu-spoke`

```bash
scripts/tofu-spoke <commande tofu> [arguments...]
```

1. Vérifie la présence de l'inventaire et du `.env`, puis charge le `.env`
   (base KeePass verrouillée : arrêt).
2. Exige `SCW_ACCESS_KEY`, `SCW_SECRET_KEY`, `SCW_ACCESS_KEY_ORG`,
   `SCW_SECRET_KEY_ORG` et `SCW_DEFAULT_ORGANIZATION_ID`.
3. Construit avec `jq`, qui lit lui-même l'environnement, les variables
   `TF_VAR_scaleway_project_credentials` et
   `TF_VAR_scaleway_organization_credentials`, puis retire les quatre clés.
4. Si `ADMIN_CONSOLE_PASSWORD` est présent, en calcule l'empreinte
   (`openssl passwd -6`, mot de passe sur l'entrée standard) dans
   `TF_VAR_admin_password_hash`. Le sel est fixe, dérivé de `KP_SPOKE` : la même
   empreinte à chaque commande, sans quoi un plan sauvegardé ne s'appliquerait
   plus. Un sel n'est pas un secret.
5. Retire le reste des secrets et des `SCW_*` génériques, neutralise le profil
   de la CLI `scw` (`SCW_CONFIG_PATH` vers un fichier qui doit rester
   inexistant).
6. Rend absolus, depuis la racine du dépôt, les chemins de plan relatifs
   (`-out=`, plan passé à `apply` ou `show`).
7. Ajoute `-var-file=configuration.tfvars.json` à `plan`, `destroy`,
   `refresh`, `import`, `console`, et à `apply` sans plan sauvegardé (un plan
   porte déjà ses variables).
8. Lance `tofu -chdir=terraform <commande>`.

L'empreinte du mot de passe de console finit dans les données de démarrage de
l'instance et dans le state ; le mot de passe lui-même n'atteint jamais
OpenTofu.

## Commandes courantes

```bash
kp-unlock
scripts/tofu-spoke init
scripts/tofu-spoke validate
scripts/tofu-spoke plan -out=infra.tfplan
scripts/tofu-spoke apply infra.tfplan
scripts/tofu-spoke output hosts
scripts/tofu-spoke output public_ips
tofu -chdir=terraform fmt -check -recursive    # ne lit ni clé ni inventaire
```

Un `apply` se valide d'abord avec l'utilisateur.
