# Accès aux machines depuis le poste

Comment un administrateur joint une machine : tunnel WireGuard
d'administration, nom du domaine externe dans le fichier hosts, connexion
SSH, et accès de secours. La préparation du poste lui-même (WSL, IPv6,
KeePass) est dans [wsl.md](wsl.md).

## Les deux chemins vers SSH

| Chemin | Quand | Adresse jointe | `SSH_ACCESS` du `.env` |
| --- | --- | --- | --- |
| Tunnel d'administration | cas courant : `ssh_sources` de l'instance est vide, le port 22 public est fermé | première adresse du réseau du tunnel (`<réseau du tunnel>` avec `::1`) | `tunnel` |
| Adresse publique | machine neuve, ou dépannage : `ssh_sources` contient au moins une plage | adresse IPv6 publique de l'instance | `public` |

L'adresse qu'utilise Ansible (`ansible_host`) est choisie par OpenTofu, pas par
le `.env` : la sortie `ansible_inventory` donne l'adresse du tunnel quand
`ssh_sources` est vide **et** que l'instance déclare `vars.wireguard.network`,
sinon l'adresse publique. `SSH_ACCESS` ne sert qu'au contrôle préalable de
`scripts/ansible-spoke` : il ne change pas l'adresse jointe, seulement le
message affiché quand la machine ne répond pas (« activer le tunnel » ou
« SSH public fermé ? »). Valeur par défaut si elle est absente : `public`.

Le détail de la bascule d'une machine neuve vers le tunnel est dans
[../reseau/wireguard.md](../reseau/wireguard.md#accès-par-le-tunnel).

## Tunnel WireGuard côté poste

Chaque administrateur est un pair du serveur WireGuard de la machine. Sa
paire de clés est créée sur son poste ; la clé privée y reste ou va dans
KeePass, entrée `JOLLYPIXEL/DEV/VPS/VPN/<pair>`, avec le fichier de tunnel en
pièce jointe ([../secrets/keepass.md](../secrets/keepass.md)).

Fichier de tunnel du pair :

```ini
[Interface]
PrivateKey = <clé privée du pair>
Address = <adresse du pair>/64

[Peer]
PublicKey = <clé publique du serveur>
Endpoint = <nom DNS de l'adresse VPN>:<port>
AllowedIPs = <réseau du tunnel>
PersistentKeepalive = 25
```

| Champ | Origine |
| --- | --- |
| `PrivateKey` | clé privée du pair, créée sur le poste |
| `Address` | `address` du pair dans `vars.wireguard.peers` de l'inventaire |
| `PublicKey` | clé publique du serveur, affichée à la fin de `scripts/ansible-spoke site --tags wireguard` |
| `Endpoint` | nom DNS de l'adresse dédiée désignée par `vars.wireguard.address_role`, et `vars.wireguard.port` ; affiché par la même commande |
| `AllowedIPs` | `vars.wireguard.network` : seul le réseau du tunnel passe par le tunnel |

Le point d'accès est une adresse IPv6 : le poste doit avoir l'IPv6
([wsl.md](wsl.md#ipv6-dans-wsl)). Le serveur n'accepte la connexion que si la
plage de l'opérateur du poste figure dans `sources` de la règle WireGuard de
`inbound_rules` (security group et pare-feu de l'OS).

En réseau miroir, WSL partage les interfaces de Windows : `ssh` et Ansible,
lancés dans WSL, empruntent un tunnel monté sur le poste. `scripts/ansible-spoke`
vérifie seulement que le port 22 de chaque machine répond dans les 5 secondes,
et dit d'activer le tunnel sinon.

Par le tunnel, la machine n'accepte que SSH, SNMP, RDP, HTTP et HTTPS, plus
ICMP ([../reseau/pare-feu.md](../reseau/pare-feu.md#tunnel-dadministration)).

## Fichier hosts : le nom du domaine externe

Les administrateurs désignent une machine par `<instance>.<domaine externe>`.
Ce nom n'est dans aucune zone DNS : il se pose dans le fichier hosts du poste.

```bash
scripts/tofu-spoke output hosts       # lignes « adresse nom » pour le fichier hosts
```

Chaque ligne associe `<instance>.<domaine externe>` à l'adresse de la machine
**dans le tunnel d'administration** quand l'instance déclare
`vars.wireguard.network`, sinon à son adresse publique. Ce nom ne répond donc
que tunnel WireGuard actif.

La ligne se pose dans le fichier hosts du poste (`/etc/hosts` ; sous Windows
`C:\Windows\System32\drivers\etc\hosts`, en administrateur). Sous WSL,
`/etc/hosts` est régénéré à chaque démarrage à partir de celui de Windows :
c'est ce dernier qu'il faut tenir à jour. Un fichier hosts n'accepte pas de
joker : une ligne par machine.

## Se connecter

```bash
ssh <compte d'administration>@<instance>.<domaine externe>   # par le tunnel WireGuard
```

Le compte d'administration (`admin_user.name` de l'inventaire, `SSH_USER` du
`.env`) est le seul autorisé, par clé uniquement ; `sudo` est sans mot de
passe. Root est refusé. Le détail de sshd est dans
[../systeme/ssh-console.md](../systeme/ssh-console.md).

La clé d'hôte est acceptée à la première connexion (`accept-new`, réglable par
`SSH_STRICT_HOST_KEY_CHECKING` du `.env`). Remplacer une instance change sa
clé d'hôte : l'ancienne ligne de `~/.ssh/known_hosts` est alors à retirer.

## Accès de secours

Si le tunnel ne répond plus, il reste la console série du fournisseur, avec
le mot de passe du compte d'administration rangé dans KeePass
([../systeme/ssh-console.md](../systeme/ssh-console.md#console-série)).
Pour rouvrir SSH public le temps d'un dépannage, voir
[../exploitation/modifications.md](../exploitation/modifications.md).
