# IP flexibles, adresses dédiées et DNS

L'instance n'a que de l'IPv6 : un bloc /64 routé vers elle, dans lequel
l'inventaire réserve une adresse par usage, chacune avec son nom DNS.
OpenTofu calcule les adresses et crée le DNS ; le rôle Ansible `network` les
pose sur la machine.

## IP flexibles

Une IP flexible IPv6 est un bloc /64 entièrement routé vers l'instance qui la
porte. Elle est déclarée dans `scaleway_public_ips`, indépendamment des
instances, qui ne font que la désigner (`public_ip_roles`).

- **Remplacer une instance garde son IP** : l'IP est une ressource à part,
  protégée contre la suppression (`prevent_destroy`). Retirer une IP de
  l'inventaire fait échouer le plan, volontairement. Pour s'en séparer
  vraiment : la sortir du state (`state rm`) puis la supprimer dans la
  console, ou lever cette protection le temps d'un `apply`.
- **Reprendre une IP existante** : renseigner son `id` (`<zone>/<uuid>`).
  Elle est alors lue, jamais créée ni supprimée. Ce cas n'a pas encore été
  éprouvé sur une IP réelle.
- **IPv4** : possible (`type: routed_ipv4`), facturée, et absente aujourd'hui.
  Une IPv4 ne peut pas porter d'adresses dédiées.

## Adresses dédiées

`addresses` prend des adresses dans le bloc. `host` est le rang de l'adresse :
16 donne `<bloc>::10`, 32 donne `<bloc>::20` (calcul `cidrhost` du bloc).
Chaque adresse a un `role` (son nom dans l'inventaire), désigné ensuite par
`address_role` dans une règle d'entrée, dans `vars.wireguard` ou dans
`vars.caddy.sites`.

Les adresses dédiées ne se réservent pas dans l'IPAM de Scaleway : l'IPAM
connaît le bloc /64 comme une seule entrée, attachée à l'instance. C'est
l'inventaire qui tient le registre des rangs utilisés, et il refuse un rang
déclaré deux fois.

## DNS

Une adresse qui porte `dns` reçoit un enregistrement AAAA `<name>.<zone>`
dans la zone du domaine public, ou dans `dns.zone`. Les zones sont dans le
projet `dns.project` (défaut `default`), commun à plusieurs projets et géré
par la clé d'organisation. Ce dépôt n'y gère que ses propres
enregistrements, jamais la zone.

```bash
scripts/tofu-spoke output public_ips
```

### Autres enregistrements

`dns.records` déclare les enregistrements qui ne viennent pas d'une adresse
dédiée : courriel (MX, SPF, DKIM, DMARC), site hébergé ailleurs, preuve de
propriété d'un domaine. Types acceptés : A, AAAA, CNAME, MX, TXT, CAA.

| Clé | Rôle |
| --- | --- |
| `zone` | zone de l'enregistrement ; défaut : le domaine public |
| `name` | sous-domaine ; `""` pour l'apex |
| `type` | type d'enregistrement |
| `data` | valeur ; un nom de domaine complet se termine par un point |
| `ttl` | durée de vie, défaut `3600` |
| `priority` | obligatoire pour un MX, interdit sinon |

Chaque enregistrement est identifié par sa zone, son nom, son type et sa
valeur : changer la valeur remplace l'enregistrement. Un enregistrement créé
à la main dans la zone reste hors de ce dépôt.

Pour le courriel, une politique DMARC commence à `p=none` et ne passe à
`quarantine` qu'après lecture des rapports, une fois SPF et DKIM alignés.

Le nom du domaine externe (`<instance>.<domaine externe>`) n'est pas un
enregistrement DNS : il se pose dans le fichier hosts du poste
([../poste/acces.md](../poste/acces.md#fichier-hosts--le-nom-du-domaine-externe)).

## Rôle `network` : poser les adresses sur la machine

OpenTofu ne configure rien sur la machine : le bloc entier est routé vers
l'instance, mais elle ne répond que sur les adresses qu'elle porte. Une
instance neuve ne répond donc sur ses noms DNS qu'après un premier passage
d'Ansible.

**Données** : variable d'hôte `network_addresses` (sortie `ansible_inventory`).

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `network_entries` | `network_addresses` | adresses à poser |
| `network_interface` | interface de la route IPv6 par défaut | interface qui les porte |
| `network_netplan_file` | `/etc/netplan/60-dedicated-addresses.yaml` | fichier du rôle |
| `network_validate` | `netplan generate` dans un dossier temporaire | contrôle avant pose |

**Ce qu'il fait** :

1. écrit le fichier netplan du rôle (droits 600), lu après celui de
   cloud-init (`50-cloud-init.yaml`), que le rôle ne modifie jamais ; netplan
   réunit les listes d'adresses des deux fichiers ;
2. le contrôle avant de le poser : copie de toute la configuration netplan
   dans un dossier temporaire et `netplan generate` sur cette copie, sans
   rien appliquer ;
3. retire son fichier s'il n'y a aucune adresse dédiée ;
4. applique (`netplan apply`) immédiatement en cas de changement ;
5. vérifie que chaque adresse est bien portée par l'interface
   (`ip -6 -json address`), sauf en simulation.

**Appliquer** :

```bash
scripts/tofu-spoke apply
scripts/ansible-spoke site --diff --tags network
```

**Vérifier**, sur la machine :

```bash
ip -6 addr show scope global
cat /etc/netplan/60-dedicated-addresses.yaml
```

**Pièges** :

- Au démarrage de l'OS, une adresse IPv6 reste un instant « en vérification »
  (détection de doublon) : un service qui tente d'écouter dessus à ce moment
  échoue. Caddy est relancé jusqu'à réussir
  ([../services/caddy.md](../services/caddy.md)).
- Le security group filtre par source et par port, pas par adresse de
  destination : réserver un port à une adresse dédiée est l'affaire du pare-feu
  de l'OS ([pare-feu.md](pare-feu.md)).
