# Filtrage : security group et pare-feu de l'OS

Deux barrières successives, alimentées par les mêmes clés de l'inventaire
(`ssh_sources`, `inbound_rules`) :

| Barrière | Posée par | Filtre sur | Ne sait pas |
| --- | --- | --- | --- |
| Security group Scaleway | OpenTofu | source, protocole, port | réserver un port à une adresse de destination |
| Pare-feu nftables de l'OS | rôle Ansible `firewall` | source, protocole, port, **adresse de destination**, interface du tunnel | — |

Le pare-feu de l'OS reprend les règles du security group et ajoute l'adresse
de destination quand une règle porte `address_role`.

## Security group

Entrée refusée par défaut ; acceptés : TCP 22 depuis `ssh_sources`, ICMP de
partout, et chaque `inbound_rules` (une règle par source). Sortie acceptée,
SMTP sortant bloqué. Détail dans
[../deploiement/opentofu.md](../deploiement/opentofu.md#security-group).

## Rôle `firewall`

**Données** : variables d'hôte `firewall_ssh_sources` et
`firewall_inbound_rules` (sortie `ansible_inventory`), et
`services.wireguard.flows` pour le tunnel.

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `firewall_ssh` | `firewall_ssh_sources`, sinon `["::/0"]` | sources SSH publiques |
| `firewall_rules` | `firewall_inbound_rules` | ports de l'inventaire |
| `firewall_tunnel_interfaces` | `[wireguard_interface]`, soit `wg0` | interfaces du tunnel d'administration |
| `firewall_tunnel_flows_default` | SSH, SNMP, RDP, HTTP, HTTPS | flux du tunnel par défaut |
| `firewall_tunnel_flows` | `services.wireguard.flows`, sinon la liste par défaut | flux acceptés par le tunnel |

**Ce qu'il fait** :

1. installe `nftables` ;
2. vérifie que SSH reste joignable par au moins un chemin : une source
   publique IPv6, ou un flux du tunnel sur le port 22 ; sinon il s'arrête
   avant de rien poser ;
3. vérifie la forme des flux du tunnel (`tcp` ou `udp`, port de 1 à 65535) ;
4. arrête et désactive `ufw` s'il est présent ;
5. écrit `/etc/nftables.conf`, contrôlé par `nft --check` avant d'être posé,
   et le charge immédiatement ;
6. active le service `nftables` (règles rechargées au démarrage).

### Jeu de règles

Table `inet filter` :

| Chaîne | Politique | Contenu |
| --- | --- | --- |
| `input` | refus | voir ci-dessous |
| `forward` | refus | aucune règle : la machine ne route rien |
| `output` | acceptation | — |

Règles de `input`, dans l'ordre :

1. boucle locale (`lo`) ;
2. ICMPv6 et ICMP (découverte des voisins, annonces de routeur, MTU) ;
3. connexions établies ou liées ; paquets invalides refusés ;
4. flux du tunnel d'administration, sur l'interface `wg0` seulement ;
5. SSH (TCP 22) : de partout si `ssh_sources` contient `::/0`, sinon depuis
   les plages IPv6 listées, ou aucune règle si la liste est vide ;
6. une règle par `inbound_rules` : `ip6 daddr <adresse>` si la règle porte
   `address_role`, `ip6 saddr { … }` sauf si les sources contiennent `::/0`,
   puis protocole, port et commentaire ;
7. compteur des paquets refusés (`refus en entree`).

### Tunnel d'administration

Par l'interface du tunnel, le pare-feu n'accepte que les flux de la cible,
plus ICMP :

| Flux | Protocole | Port |
| --- | --- | --- |
| SSH | tcp | 22 |
| SNMP | udp | 161 |
| RDP | tcp | 3389 |
| HTTP | tcp | 80 |
| HTTPS | tcp | 443 |

La liste est dans le rôle `firewall` (`firewall_tunnel_flows_default`) et se
remplace par `vars.wireguard.flows` de l'instance : `name`, `protocol`,
`port`. Plusieurs flux sont ouverts avant que le service existe : un flux
ouvert n'implique pas qu'un service écoute.

**Appliquer** :

```bash
scripts/tofu-spoke apply
scripts/ansible-spoke site --diff --tags firewall
scripts/ansible-spoke site --diff --tags wireguard,firewall   # après un changement du tunnel
```

**Vérifier**, sur la machine :

```bash
sudo nft list ruleset
sudo nft list chain inet filter input     # compteur « refus en entree »
```

**Pièges** :

- Seules les sources IPv6 (celles qui contiennent `:`) sont reprises par le
  pare-feu de l'OS. Une plage IPv4 de `ssh_sources` ou `inbound_rules` ouvre
  le security group mais pas la machine.
- Fermer SSH public (`ssh_sources` vide) ferme le port 22 deux fois : dans le
  security group par `scripts/tofu-spoke apply`, dans l'OS par le passage
  suivant d'Ansible. **Rouvrir** demande les deux : le security group s'ouvre
  par OpenTofu, mais le pare-feu de l'OS ne se rouvre que par Ansible (donc par
  le tunnel) ou par la console série.
- Un `address_role` qui ne désigne aucune adresse dédiée des blocs de
  l'instance est refusé par OpenTofu au `plan` : il donnerait une règle sans
  adresse de destination, donc ouverte sur toutes les adresses.
- Les règles du tunnel ne sont posées que si l'instance déclare un tunnel
  (`vars.wireguard`).
