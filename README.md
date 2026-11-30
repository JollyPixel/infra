# infra

VPS infrastructure setup

## Structure

| Chemin | Rôle |
| --- | --- |
| `configuration.tfvars.json` | inventaire : la seule donnée de l'infrastructure (projet, domaines, clés SSH, IP, instances) |
| `terraform/` | stack OpenTofu : projet Scaleway, clés SSH, IP flexibles, security groups, instances, cloud-init |
| `ansible/` | stack Ansible : configuration des machines provisionnées |
| `docs/` | socle documentaire |
| `scripts/` | `tofu-spoke` (wrapper OpenTofu), `kp-project-key` et scripts additionnels éventuels |
| `.env.example` | modèle du `.env` local (jamais versionné) |

Les deux stacks se gèrent séparément. `terraform/` produit ce dont `ansible/` a besoin pour démarrer : la sortie `ansible_inventory`.

## Documentation

| Document | Contenu |
| --- | --- |
| [AGENTS.md](AGENTS.md) | mécanique d'ensemble et règles, pour les humains et les agents IA |
| [docs/POSTE.md](docs/POSTE.md) | préparation du poste Windows + WSL, IPv6, commandes KeePass |
| [docs/KEEPASS.md](docs/KEEPASS.md) | arborescence et conventions des secrets |
| [docs/EXPLOITATION.md](docs/EXPLOITATION.md) | déploiement, state, connexion, modifications courantes |

## Utilisation

```bash
cp .env.example .env && chmod 600 .env   # compléter MAIL et USER_ID
kp-unlock
scripts/tofu-spoke init
scripts/tofu-spoke plan -out=infra.tfplan
scripts/tofu-spoke apply infra.tfplan
```

Aucun secret n'est versionné : le `.env` ne contient que des références, lues dans KeePass par `kp-env`. Le state est local au poste et ne doit jamais être versionné, le dépôt étant public.
