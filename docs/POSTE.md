# Poste de travail : Windows et WSL

Ce qu'un poste doit avoir pour déployer cette infrastructure. La préparation
complète d'un poste Windows + WSL2 Debian (paquets, clés SSH, KeePass, signature
Git) est décrite et outillée dans un dépôt séparé, `guismojames/wsl` : ce
document n'en reprend que ce que ce dépôt-ci utilise.

## Outils

| Outil | Version éprouvée | Usage |
| --- | --- | --- |
| WSL2, Debian | WSL 3.0, Windows 11 | environnement d'exécution |
| OpenTofu (`tofu`) | 1.13 (>= 1.12 requis) | déploiement ; dépôt APT officiel d'OpenTofu |
| `keepassxc-cli` | 2.7 | lecture et écriture de la base KeePass |
| `keyctl` (paquet `keyutils`) | — | garde le mot de passe maître en mémoire |
| `keychain` | 2.8 | agent SSH partagé entre les shells |
| Ansible (`ansible-core`, `ansible-lint`) | 2.22 | configuration des machines ; installé par `pipx install --include-deps ansible` |
| `jq`, `git`, `curl` | — | wrapper et contrôles |

```bash
sudo apt-get install -y git keepassxc keyutils keychain jq curl
```

OpenTofu ne vient pas des dépôts Debian : suivre l'installation par dépôt APT
de la documentation d'OpenTofu, puis `tofu version`.

## IPv6 dans WSL

L'instance n'a qu'une adresse IPv6. Par défaut WSL2 est en réseau NAT, qui ne
transmet pas l'IPv6 de Windows : `ssh` et Ansible échouent alors depuis WSL,
même si Windows a une IPv6 fonctionnelle.

Le correctif est le réseau miroir, dans `C:\Users\<utilisateur>\.wslconfig` :

```ini
[wsl2]
networkingMode=mirrored
dnsTunneling=true
```

Il s'applique après `wsl --shutdown` dans PowerShell (toutes les distributions
et tous les terminaux WSL sont arrêtés), puis réouverture du terminal.

Contrôles, dans WSL :

```bash
ip -6 addr show scope global          # au moins une adresse
curl -6 -s -o /dev/null -w '%{http_code}\n' https://www.google.com   # 200
```

Le test doit viser un site qui a une adresse IPv6 : `api.scaleway.com` n'en a
pas, un échec sur ce nom ne prouve rien.

En attendant le redémarrage de WSL, le client SSH de Windows fonctionne :
`C:\Windows\System32\OpenSSH\ssh.exe <compte d'administration>@<adresse IPv6>`.

Effets du réseau miroir à connaître : WSL et Windows partagent `localhost` et
les mêmes interfaces ; un service à l'écoute dans WSL est filtré par le
pare-feu Hyper-V de Windows.

## Commandes KeePass du poste

Fournies par le dépôt de préparation du poste, installées dans `~/.local/bin`.
Elles lisent le chemin de la base et du fichier clé (`KP_DB`, `KP_KEYFILE`)
dans le `.env` de ce dépôt-là, qui ne contient aucun secret.

| Commande | Effet |
| --- | --- |
| `kp-unlock` | demande le mot de passe maître et le garde en mémoire (trousseau du noyau) pendant 8 h ; charge ensuite les clés SSH du groupe `SSH/` dans l'agent |
| `kp-lock` | oublie le mot de passe maître |
| `kp <commande keepassxc-cli> …` | n'importe quelle commande sans ressaisir le mot de passe : `kp ls -R -f` |
| `kp get <entrée> [attribut]` | écrit le mot de passe ou un attribut d'une entrée |
| `kp-env VAR='Groupe/Entrée[:Attribut]' …` | une seule ouverture de la base, sort des `export VAR='…'` à évaluer ; tout ou rien : aucun export si une référence manque |

`kp-unlock` est le seul geste réservé à l'utilisateur : le mot de passe maître
ne se transmet ni à un script ni à un agent.

## Clé SSH

Il n'y a pas de clé SSH propre au projet : chaque administrateur utilise sa clé
personnelle ECDSA P-384, dont la partie publique est déclarée dans
l'inventaire `configuration.tfvars.json`. Sur le poste, la clé privée est chiffrée et sa
phrase de passe est dans KeePass (entrée `SSH/p384`, attribut `path` = chemin
de la clé) ; `kp-unlock` la charge dans l'agent.

## Git

Commits et tags signés par SSH avec cette même clé (`gpg.format ssh`,
`commit.gpgsign true`), adresse `noreply` de GitHub comme courriel : le dépôt
est public. Remote en SSH : `git@github.com:JollyPixel/infra.git`.

## Mise en route du dépôt

```bash
git clone git@github.com:JollyPixel/infra.git && cd infra
cp .env.example .env && chmod 600 .env    # compléter MAIL, USER_ID et SSH_USER
# configuration.tfvars.json : le recevoir du poste qui a déployé (confidentiel),
# ou partir du modèle pour une nouvelle infrastructure :
#   cp configuration.tfvars.json.example configuration.tfvars.json && chmod 600 configuration.tfvars.json
kp-unlock
scripts/tofu-spoke init
```

Puis lire [EXPLOITATION.md](EXPLOITATION.md) : le state n'est pas dans le dépôt.
