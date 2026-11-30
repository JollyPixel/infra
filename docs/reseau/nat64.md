# Services sans IPv6 : rôle `network_nat64`

La machine n'a pas d'IPv4. Un service qui n'a pas d'adresse IPv6, comme
`github.com`, lui est donc injoignable par lui-même. Le rôle `network_nat64`
le rend joignable à travers un service **DNS64/NAT64 public**, par un
complément de configuration de `systemd-resolved`. Seuls les domaines listés
dans `network_nat64_domains` passent par ce service ; tous les autres noms
restent résolus par les résolveurs de l'hébergeur.

Le rôle est joué juste après `network` (tag `network_nat64`).

## Principe

1. **DNS64** : pour un nom des domaines listés, `systemd-resolved` interroge
   les résolveurs du fournisseur NAT64 (`network_nat64_dns`). Si le nom n'a
   qu'une adresse IPv4, le résolveur fabrique une adresse IPv6 qui l'encode,
   prise dans le préfixe NAT64 du fournisseur. Un nom qui a déjà une adresse
   IPv6 la reçoit telle quelle.
2. **NAT64** : la machine se connecte en IPv6 à cette adresse fabriquée. Le
   préfixe est routé vers la passerelle du fournisseur, qui relaie le trafic
   vers l'adresse IPv4 réelle et renvoie les réponses.

Rien ne change pour les programmes : ils résolvent un nom, obtiennent une
adresse IPv6 et s'y connectent. Le reste du trafic de la machine ne passe pas
par le fournisseur.

## Variables

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `network_nat64_enabled` | `true` | `false` retire le complément de configuration |
| `network_nat64_dns` | trois résolveurs DNS64 d'un service public (voir `ansible/roles/network_nat64/defaults/main.yml`) | résolveurs DNS64 ; le rôle échoue si la liste est vide. Le service ne s'engage sur aucune disponibilité : en garder plusieurs |
| `network_nat64_domains` | `github.com`, `githubusercontent.com`, `githubassets.com`, `pnpm.io` | domaines résolus par ces résolveurs, sous-domaines compris ; **liste vide : tous les noms** passent par le fournisseur |
| `network_nat64_check_host` | `github.com` | nom sans IPv6 qui sert au contrôle final |

Ajouter un domaine à `network_nat64_domains` est la façon de rendre joignable
un nouveau service sans IPv6. Ces variables ne viennent pas de l'inventaire :
une modification touche le code du rôle.

## Ce que fait le rôle

1. vérifie que `network_nat64_dns` n'est pas vide ;
2. pose `/etc/systemd/resolved.conf.d/80-nat64.conf` (section `[Resolve]`) :
   - `DNS=` : les résolveurs de `network_nat64_dns` ;
   - `Domains=` : chaque domaine de `network_nat64_domains` précédé de `~`
     (domaine de routage : seules les requêtes de ce domaine vont à ces
     résolveurs), ou `~.` si la liste est vide (toutes les requêtes) ;
3. avec `network_nat64_enabled: false`, supprime ce fichier ;
4. redémarre `systemd-resolved` en cas de changement (sauté en simulation) ;
5. contrôle par l'usage : `resolvectl query --type=AAAA <network_nat64_check_host>`,
   puis une requête HTTPS `HEAD` vers ce nom, qui doit répondre 200, 301 ou
   302 (trois nouvelles tentatives à 5 secondes d'intervalle). Ce contrôle
   n'est pas joué en simulation.

## Appliquer et vérifier

```bash
scripts/ansible-spoke site --diff --tags network_nat64
```

Sur la machine :

```bash
resolvectl status                              # résolveurs et domaines de routage globaux
resolvectl query --type=AAAA github.com        # adresse IPv6 fabriquée, préfixe du fournisseur
curl -6 -sI https://github.com                 # réponse HTTP à travers la passerelle
git clone https://github.com/<organisation>/<dépôt>.git
```

`resolvectl query` doit indiquer, pour un domaine listé, une réponse venue
d'un des résolveurs de `network_nat64_dns`. Un nom hors liste (par exemple le
domaine public de l'infrastructure) doit rester résolu par les résolveurs de
l'hébergeur.

## Ce que cela implique

- **Dépendance à un service public gratuit.** Le fournisseur NAT64 ne prend
  aucun engagement de disponibilité. S'il s'arrête, les domaines listés
  redeviennent injoignables (clonage de dépôts, téléchargements depuis GitHub,
  `pnpm`), sans effet sur le reste de la machine. Garder plusieurs résolveurs
  dans `network_nat64_dns` couvre la panne d'un seul d'entre eux, pas celle du
  service.
- **Un tiers voit la destination du trafic.** Le fournisseur reçoit les
  requêtes DNS des domaines listés et relaie leur trafic : il sait quels
  services la machine joint, quand, et quel volume elle échange. Il peut
  aussi interrompre ce trafic. Il **ne peut pas le lire** : HTTPS et SSH
  restent chiffrés de bout en bout entre la machine et le service, et le
  certificat du service est vérifié comme d'habitude. C'est la raison de la
  liste de domaines : avec une liste vide, le fournisseur verrait toutes les
  requêtes DNS de la machine.
- **Conditions d'usage du fournisseur.** Le service est offert pour un usage
  raisonnable, sans abus : des clonages et des téléchargements ponctuels, pas
  un trafic soutenu ni un service de production qui en dépendrait.
- **Alternative.** Une IPv4 flexible (`type: routed_ipv4` dans
  `scaleway_public_ips`), payante, supprime l'intermédiaire et la dépendance ;
  voir [adresses-dns.md](adresses-dns.md#ip-flexibles) et
  [../exploitation/modifications.md](../exploitation/modifications.md#inventaire).
  Le rôle peut alors être désactivé (`network_nat64_enabled: false`).

## Pièges

- Un service sans IPv6 dont le domaine n'est pas listé reste injoignable :
  l'erreur est en général `Could not resolve host` ou
  `Network is unreachable`. L'ajouter à `network_nat64_domains`.
- Un domaine listé couvre ses sous-domaines (`~github.com` vaut aussi pour
  `api.github.com` ou `codeload.github.com`), mais pas un domaine voisin :
  les fichiers bruts de GitHub viennent de `githubusercontent.com`, d'où son
  entrée.
- Le contrôle final exige que `network_nat64_check_host` réponde en HTTPS :
  une panne du fournisseur fait échouer le rôle, et donc un passage complet de
  `site`.
- La passerelle NAT64 ne relaie que vers des adresses IPv4 publiques ; elle ne
  sert pas à joindre un réseau privé.
