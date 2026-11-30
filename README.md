# infra

VPS infrastructure setup

## Structure

| Chemin | Rôle |
| --- | --- |
| `configuration.tfvars.json` | inventaire : la seule donnée de l'infrastructure (projet, domaines, clés SSH, IP, instances) |
| `terraform/` | stack OpenTofu : projet Scaleway, clés SSH, IP flexibles, security groups, instances, cloud-init |
| `ansible/` | stack Ansible : configuration des machines provisionnées |
| `docs/` | socle documentaire |
| `scripts/` | `tofu-spoke` (wrapper OpenTofu) et scripts additionnels éventuels |
| `.env.example` | modèle du `.env` local (jamais versionné) |

Les deux stacks se gèrent séparément. `terraform/` produit ce dont `ansible/` a besoin pour démarrer : la sortie `ansible_inventory`.

## Prérequis

OpenTofu >= 1.12 (le CLI HashiCorp Terraform est refusé), `jq`, KeePassXC et les commandes `kp-unlock` / `kp-env` du poste.

## Secrets

Aucun secret n'est versionné. Le `.env` local ne contient que des références : les valeurs sont lues dans KeePass par `kp-env`, base déverrouillée par `kp-unlock`.

```bash
cp .env.example .env && chmod 600 .env   # puis compléter les <valeurs>
kp-unlock
```

## Utilisation

Le code ne porte aucune valeur : toute évolution de l'infrastructure se fait dans `configuration.tfvars.json`.

```bash
scripts/tofu-spoke init
scripts/tofu-spoke plan -out=infra.tfplan
scripts/tofu-spoke apply infra.tfplan
scripts/tofu-spoke output -json ansible_inventory > ansible/inventory.json
```

cloud-init n'agit qu'au premier démarrage : il pose le compte d'administration, ses clés SSH et un `sshd` durci (clé uniquement, pas de root). Modifier le modèle ne touche pas une instance existante ; pour le réappliquer, la remplacer (`plan -replace=...`).

## State

Le state est local au poste (`terraform/terraform.tfstate`, ignoré par git) : une seule personne peut appliquer. Il ne doit jamais être versionné, le dépôt étant public.
