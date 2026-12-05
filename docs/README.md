# Documentation

Le point d'entrée est [architecture.md](architecture.md) : les deux couches,
le chemin des données et les limites actuelles. Les règles vérifiables sont
dans le code (`scripts/check`, `tests/`, `terraform/tests/`) ; AGENTS.md ne
garde que les consignes destinées aux agents IA.

Aucun des documents ci-dessous ne contient de valeur réelle de l'infrastructure : les espaces réservés
`<instance>`, `<domaine public>`, `<compte d'administration>`,
`<réseau du tunnel>`… désignent des valeurs qui ne sont que dans l'inventaire
local.

## Vue d'ensemble

| Document | Contenu |
| --- | --- |
| [architecture.md](architecture.md) | les deux couches, chemin des données, ce qui est déployé, accès, limites actuelles |

## Poste de travail

| Document | Contenu |
| --- | --- |
| [poste/wsl.md](poste/wsl.md) | préparation du poste Windows + WSL : outils, IPv6 en réseau miroir, commandes KeePass, clé SSH, Git, mise en route du dépôt |
| [poste/acces.md](poste/acces.md) | joindre une machine : tunnel WireGuard côté poste, fichier hosts pour le domaine externe, connexion SSH, `SSH_ACCESS`, accès de secours |

## Secrets

| Document | Contenu |
| --- | --- |
| [secrets/keepass.md](secrets/keepass.md) | arborescence et conventions de KeePass, deux clés Scaleway, `scripts/kp-project-key`, renouvellements |
| [secrets/env.md](secrets/env.md) | variables du `.env` (dont les secrets de l'application), bloc `kp-env`, ce que chaque wrapper garde ou retire |

## Déploiement

| Document | Contenu |
| --- | --- |
| [deploiement/opentofu.md](deploiement/opentofu.md) | ressources Scaleway, security group, cloud-init, deux identités, sorties, `scripts/tofu-spoke` |
| [deploiement/inventaire.md](deploiement/inventaire.md) | référence de `configuration.tfvars.json` : chaque clé, défauts, contrôles, `vars` transmises à Ansible |
| [deploiement/ansible.md](deploiement/ansible.md) | inventaire dynamique, variables d'hôte, `scripts/ansible-spoke`, ordre des rôles, conventions, `cloud_init_wait` |

## Réseau

| Document | Contenu |
| --- | --- |
| [reseau/adresses-dns.md](reseau/adresses-dns.md) | IP flexibles, adresses dédiées d'un bloc IPv6, DNS dans le projet commun, rôle `network` |
| [reseau/nat64.md](reseau/nat64.md) | rôle `network_nat64` : services sans IPv6 (dont `github.com`) par un DNS64/NAT64 public, domaines listés, ce que cela implique |
| [reseau/pare-feu.md](reseau/pare-feu.md) | security group et rôle `firewall` : règles, adresse de destination, flux du tunnel |
| [reseau/wireguard.md](reseau/wireguard.md) | rôle `wireguard`, ajout d'un pair, accès SSH et Ansible par le tunnel |

## Système

| Document | Contenu |
| --- | --- |
| [systeme/ssh-console.md](systeme/ssh-console.md) | rôles `sshd` et `console` : sshd par clé, mot de passe pour la console série |
| [systeme/outils.md](systeme/outils.md) | rôle `tools` : outils de base de diagnostic, transfert et édition |
| [systeme/swap.md](systeme/swap.md) | rôle `swap` : espace d'échange en fichier (pas de LVM), taille et `vm.swappiness` |
| [systeme/durcissement.md](systeme/durcissement.md) | rôle `hardening` : noyau, modules, limites et images mémoire, audit, sessions, bannières, droits, clavier, fuseau, mises à jour de sécurité |
| [systeme/mises-a-jour.md](systeme/mises-a-jour.md) | rôle `auto_update` : mise à jour complète le dimanche à 05:00 (Paris), redémarrage, calendrier des tâches planifiées |
| [systeme/journaux.md](systeme/journaux.md) | rôles `journald` et `logrotate` : journal systemd borné, rotation horaire par taille, compression zstd |
| [systeme/apparmor.md](systeme/apparmor.md) | rôle `apparmor`, profils portés par les rôles de service, `attach_disconnected`, sortie de l'apprentissage |
| [systeme/antivirus.md](systeme/antivirus.md) | rôle `clamav` : signatures, analyse planifiée sans démon résident, rotation du journal |

## Services

| Document | Contenu |
| --- | --- |
| [services/caddy.md](services/caddy.md) | rôle `caddy` : dépôt de l'éditeur, HTTPS seul par TLS-ALPN-01, page de maintenance (upstream arrêté, injoignable ou figé), délais de l'upstream, relance après échec, profil AppArmor |
| [services/nodejs.md](services/nodejs.md) | rôle `nvm` : version majeure tenue par Ansible, lien stable `/srv/node/current`, paquets de la distribution écartés, mise à jour du dimanche services arrêtés, nettoyage des anciennes versions |
| [services/runner.md](services/runner.md) | rôle `runner` : déploiement tiré de l'application, deux comptes, `vars.runner`, secrets, déclenchements, commit précis, retour arrière, confinement, fenêtre du dimanche, limites |

## Exploitation

| Document | Contenu |
| --- | --- |
| [exploitation/state-et-reprise.md](exploitation/state-et-reprise.md) | premier déploiement, inventaire et state locaux, reprise sur un autre poste, contrôles avant commit |
| [exploitation/modifications.md](exploitation/modifications.md) | modifications courantes, dans l'inventaire et hors inventaire |
