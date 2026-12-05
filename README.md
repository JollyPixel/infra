# infra

VPS infrastructure setup

## Structure

| Chemin | Rôle |
| --- | --- |
| `configuration.tfvars.json` | inventaire : la seule donnée de l'infrastructure (projet, domaines, clés SSH, IP, DNS, instances) ; confidentiel, local au poste, jamais versionné |
| `configuration.tfvars.json.example` | modèle de l'inventaire |
| `terraform/` | stack OpenTofu : projet Scaleway, clés SSH, IP flexibles, security groups, instances, cloud-init |
| `ansible/` | stack Ansible : un rôle par couche (réseau, NAT64, sshd, console série, outils, durcissement, mises à jour, journaux, AppArmor, antivirus, WireGuard, pare-feu, Caddy, Node.js, espace d'échange, déploiement de l'application) |
| `docs/` | documentation par thème : poste, secrets, déploiement, réseau, système, services, exploitation |
| `scripts/` | `tofu-spoke` (wrapper OpenTofu), `ansible-spoke` (wrapper Ansible), `kp-project-key` |
| `.env.example` | modèle du `.env` local (jamais versionné) |

Les deux stacks se gèrent séparément. `terraform/` produit ce dont `ansible/` a besoin pour démarrer : la sortie `ansible_inventory`.

## Documentation

| Document | Contenu |
| --- | --- |
| [AGENTS.md](AGENTS.md) | consignes pour les agents IA ; les règles vérifiables sont dans `scripts/check` |
| [docs/README.md](docs/README.md) | sommaire de la documentation détaillée |
| [docs/architecture.md](docs/architecture.md) | vue d'ensemble : les deux couches, chemin des données, limites |
| [docs/poste/wsl.md](docs/poste/wsl.md) | préparation du poste Windows + WSL, IPv6, commandes KeePass |
| [docs/poste/acces.md](docs/poste/acces.md) | tunnel WireGuard côté poste, fichier hosts, connexion SSH |
| [docs/secrets/keepass.md](docs/secrets/keepass.md) | arborescence et conventions des secrets |
| [docs/exploitation/state-et-reprise.md](docs/exploitation/state-et-reprise.md) | premier déploiement, state, reprise sur un autre poste |
| [docs/services/runner.md](docs/services/runner.md) | déploiement de l'application : tiré par la machine, à chaque démarrage ou à la demande |
| [docs/exploitation/modifications.md](docs/exploitation/modifications.md) | modifications courantes |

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
