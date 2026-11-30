# Outils de base : rôle `tools`

Le rôle `tools` installe les outils d'une machine d'administration : de quoi
diagnostiquer le réseau et le système, transférer des fichiers et éditer.
Aucun compilateur ni outil de développement. Aucune version n'est fixée :
les paquets suivent les mises à jour de l'OS.

## Paquets

| Usage | Paquets |
| --- | --- |
| Transfert et sources | `git`, `curl`, `wget`, `rsync`, `ca-certificates` |
| Données et archives | `jq`, `unzip`, `zip`, `zstd` |
| Réseau et DNS | `bind9-dnsutils`, `net-tools`, `iproute2`, `iputils-ping`, `traceroute`, `mtr-tiny`, `tcpdump` |
| Système | `htop`, `ncdu`, `lsof`, `tree`, `less` |
| Session et édition | `tmux`, `vim`, `bash-completion` |

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `tools_packages` | la liste ci-dessus | outils communs |
| `tools_packages_extra` | vide | outils propres à une machine, en plus de la liste commune |

Le rôle installe `tools_packages + tools_packages_extra` par `apt`
(`state: present`, cache rafraîchi s'il date de plus d'une heure). Il n'en
désinstalle aucun : retirer un nom de la liste ne retire pas le paquet.

**Appliquer** : `scripts/ansible-spoke site --diff --tags tools`.

**Vérifier** : `dpkg -l <paquet>` sur la machine.

**Piège** : la machine n'a que de l'IPv6 ; un outil qui vise un service
joignable seulement en IPv4 échoue, sauf si son domaine est dans
`network_nat64_domains` (c'est le cas de `github.com`), qui le fait passer
par un service NAT64 public ([../reseau/nat64.md](../reseau/nat64.md)).
