# infra

VPS infrastructure setup

## Structure

| Chemin | Rôle |
| --- | --- |
| `configuration.tfvars.json` | inventaire : la seule donnée de l'infrastructure (projet, domaines, clés SSH, IP, DNS, instances) ; confidentiel, local au poste, jamais versionné |
| `configuration.tfvars.json.example` | modèle de l'inventaire |
| `terraform/` | stack OpenTofu : projet Scaleway, clés SSH, IP flexibles, security groups, instances, cloud-init |
| `ansible/` | stack Ansible : un rôle par couche (réseau, sshd, durcissement, AppArmor, antivirus, WireGuard, pare-feu, Caddy, Node.js) |
| `docs/` | socle documentaire |
| `scripts/` | `tofu-spoke` (wrapper OpenTofu), `ansible-spoke` (wrapper Ansible), `kp-project-key` |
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
cp .env.example .env && chmod 600 .env   # compléter les <valeurs>
cp configuration.tfvars.json.example configuration.tfvars.json && chmod 600 configuration.tfvars.json   # idem
kp-unlock
scripts/tofu-spoke init
scripts/tofu-spoke plan -out=infra.tfplan
scripts/tofu-spoke apply infra.tfplan
scripts/ansible-spoke site --check --diff
scripts/ansible-spoke site --diff
```

Aucun secret n'est versionné : le `.env` ne contient que des références, lues dans KeePass par `kp-env`. L'inventaire et le state sont locaux au poste et ne doivent jamais être versionnés, le dépôt étant public.
