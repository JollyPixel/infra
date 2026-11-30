# Tunnel d'administration WireGuard

La machine porte un serveur WireGuard ; chaque administrateur en est un pair.
Le tunnel est le chemin normal de l'administration : quand `ssh_sources` est
vide, SSH n'est joignable que par lui, et Ansible l'emprunte aussi. Le côté
poste (fichier de tunnel, fichier hosts) est dans
[../poste/acces.md](../poste/acces.md).

## Données

Tout vient de `vars.wireguard` de l'instance, lu par Ansible sous
`services.wireguard` :

| Clé | Rôle |
| --- | --- |
| `address_role` | adresse dédiée du point d'accès ; son nom DNS sert de `Endpoint` aux pairs |
| `port` | port UDP d'écoute ; défaut 51820 |
| `network` | réseau du tunnel, `<préfixe>::/<longueur>` ; le serveur prend `<préfixe>::1` |
| `peers[]` | `name`, `public_key`, `address` (adresse du pair dans le réseau du tunnel) |
| `flows[]` | flux acceptés par le tunnel, lus par le rôle `firewall` ([pare-feu.md](pare-feu.md#tunnel-dadministration)) |

Il faut aussi une règle `inbound_rules` UDP sur ce port, avec
`address_role` égal à celui du tunnel et les plages des opérateurs des
administrateurs dans `sources` : elle ouvre le security group et le
pare-feu de l'OS.

OpenTofu lit `network` pour deux sorties : l'adresse de connexion d'Ansible
(`ansible_host`, quand `ssh_sources` est vide) et les lignes `hosts`.

## Rôle `wireguard`

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `wireguard_config` | `services.wireguard` | données du service |
| `wireguard_interface` | `wg0` | interface |
| `wireguard_port` | `port`, sinon 51820 | port d'écoute |
| `wireguard_network` | `network` | réseau du tunnel |
| `wireguard_peers` | `peers`, sinon vide | pairs |
| `wireguard_endpoint` | nom DNS de l'adresse `address_role` | point d'accès affiché |
| `wireguard_server_address` | `<préfixe>::1/<longueur>` | adresse du serveur |
| `wireguard_private_key_file` | `/etc/wireguard/server.key` | clé privée du serveur |

**Ce qu'il fait** :

1. vérifie la forme de `network` (`<préfixe>::/<longueur>`) ;
2. installe `wireguard-tools` ;
3. crée la clé privée du serveur **sur la machine**, une seule fois (droits
   600) ; elle n'en sort jamais et n'est pas dans le fichier de
   configuration : `PostUp` la charge au démarrage de l'interface ;
4. écrit `/etc/wireguard/wg0.conf` : adresse, port d'écoute, et un bloc
   `[Peer]` par pair, trié par nom, avec `AllowedIPs = <adresse du pair>/128` ;
5. active `wg-quick@wg0` ;
6. en cas de changement, recharge les pairs par `wg syncconf` sans couper les
   tunnels établis ;
7. affiche la clé publique du serveur, le point d'accès, l'adresse du serveur
   dans le tunnel et le nombre de pairs.

Le serveur écoute sur toutes les adresses : c'est le pare-feu qui réserve le
port à l'adresse dédiée et aux sources autorisées.

**Appliquer** :

```bash
scripts/tofu-spoke apply
scripts/ansible-spoke site --diff --tags wireguard,firewall
```

**Vérifier**, sur la machine :

```bash
sudo wg show                       # pairs, dernière poignée de main
systemctl status wg-quick@wg0
```

## Ajouter un pair

1. créer sa paire de clés sur son poste ; la clé privée y reste (ou va dans KeePass) ;
2. l'ajouter à `vars.wireguard.peers` de l'instance : `name`, `public_key`,
   `address` (une adresse libre du réseau du tunnel) ;
3. si sa connexion sort d'un opérateur non encore autorisé, ajouter la plage à
   `sources` de la règle WireGuard dans `inbound_rules` ;
4. `scripts/tofu-spoke apply`, puis `scripts/ansible-spoke site --tags wireguard,firewall` ;
5. lui transmettre la clé publique du serveur et le point d'accès affichés,
   pour son fichier de tunnel ([../poste/acces.md](../poste/acces.md#tunnel-wireguard-côté-poste)).

## Accès par le tunnel

Quand `ssh_sources` est vide, le port 22 public est fermé deux fois (security
group et pare-feu de l'OS) et la sortie `ansible_inventory` donne pour
`ansible_host` l'adresse de la machine dans le tunnel. Le `.env` le déclare
par `SSH_ACCESS=tunnel` : `scripts/ansible-spoke` vérifie alors que la machine
répond avant de lancer Ansible, et dit d'activer le tunnel si ce n'est pas le
cas.

Ordre pour une machine neuve : `ssh_sources` non vide et `SSH_ACCESS=public`
pour le premier passage d'Ansible (qui installe le tunnel), puis `ssh_sources`
vide, `scripts/tofu-spoke apply`, `SSH_ACCESS=tunnel` et un second passage.

Si le tunnel ne répond plus, il reste la console série du fournisseur
([../systeme/ssh-console.md](../systeme/ssh-console.md#console-série)).

## Pièges

- Un changement d'adresse ou de port du serveur n'est pas appliqué par
  `wg syncconf` : il faut redémarrer l'interface à la main
  (`sudo systemctl restart wg-quick@wg0`), ce qui coupe les tunnels, dont
  celui par lequel on est peut-être connecté.
- Le rôle n'est joué que si l'instance déclare `vars.wireguard`
  (`ansible/site.yml`) ; sans tunnel, `ssh_sources` ne peut pas être vide :
  OpenTofu le refuse.
- `address_role` doit désigner une adresse qui porte un nom DNS.
- `ansible_host` ne passe au tunnel que si `ssh_sources` est vide **et**
  `network` déclaré ; avec `ssh_sources` vide sans `network`, Ansible vise
  l'adresse publique, fermée.
