# Vue d'ensemble

Le dépôt décrit un VPS de développement en deux couches qui se gèrent
séparément :

| Couche | Outil | Agit sur | Entrée | Sortie |
| --- | --- | --- | --- | --- |
| Ressources | OpenTofu (`terraform/`) | API Scaleway | inventaire `configuration.tfvars.json`, clés Scaleway depuis KeePass | state local, dont la sortie `ansible_inventory` |
| Machines | Ansible (`ansible/`) | OS des instances, par SSH | sortie `ansible_inventory`, `.env` (clé SSH, mot de passe de console, secrets de l'application) | configuration de l'OS et des services, moyens de déploiement de l'application |
| Application | la machine elle-même (rôle `runner`) | code de l'application | dépôt de code public, cloné en HTTPS | version construite et en service |

Entre les deux, cloud-init prépare chaque instance à son premier démarrage :
compte d'administration, clés SSH, sshd durci, mot de passe de console.
Après les deux, la machine déploie seule l'application : elle va chercher
son code, le construit et bascule, à chaque démarrage de l'OS ou à la
demande ([services/runner.md](services/runner.md)).

## Chemin des données

```text
1. KeePass ──(kp-env, lu par le .env)──> scripts/tofu-spoke
2. configuration.tfvars.json ──(-var-file)──> tofu, dans terraform/
3. tofu ──> API Scaleway, et terraform/terraform.tfstate
4. terraform.tfstate ──(sortie ansible_inventory, ansible/inventory/tofu_state.py)──> Ansible
5. KeePass ──(.env : clé SSH, mot de passe de console)──> scripts/ansible-spoke
6. ansible-playbook ──(SSH, par le tunnel WireGuard ou l'adresse publique)──> instance
7. KeePass ──(.env, vars.runner.secrets)──> fichier d'environnement de l'application, sur l'instance
8. forge du code ──(clonage HTTPS, tiré par l'instance)──> construction, bascule, service
```

- **Une seule donnée** : l'inventaire, confidentiel et local. Le code ne porte
  aucune valeur propre à l'infrastructure.
- **Aucun secret dans un fichier du dépôt** : le `.env` ne contient que des
  références KeePass, résolues à chaque commande.
- **Ansible ne lit pas l'inventaire directement** : il lit la sortie
  `ansible_inventory` du state. D'où la règle : après une modification de
  l'inventaire, `scripts/tofu-spoke apply` d'abord.

## Ce que le dépôt déploie

| Élément | Description | Détail |
| --- | --- | --- |
| Projet Scaleway | un projet nommé `<CLIENT>-<ENV>-<PROJET>` | [deploiement/opentofu.md](deploiement/opentofu.md) |
| Clé API du projet | une application IAM `<projet>.opentofu`, droits limités au projet | [secrets/keepass.md](secrets/keepass.md) |
| Clés SSH | celles des administrateurs, enregistrées dans le projet | [deploiement/inventaire.md](deploiement/inventaire.md) |
| IP flexibles | des blocs IPv6 /64, commandés indépendamment des instances ; aucune IPv4 aujourd'hui | [reseau/adresses-dns.md](reseau/adresses-dns.md) |
| Adresses dédiées | des adresses prises dans un bloc, une par usage | [reseau/adresses-dns.md](reseau/adresses-dns.md) |
| DNS | un enregistrement AAAA par adresse dédiée, dans une zone du projet DNS commun | [reseau/adresses-dns.md](reseau/adresses-dns.md) |
| Security groups | entrée refusée sauf SSH, ICMP et ports de l'inventaire | [reseau/pare-feu.md](reseau/pare-feu.md) |
| Instances | sans VPC ; SSH par clé uniquement sur le compte d'administration, root interdit | [systeme/ssh-console.md](systeme/ssh-console.md) |

Sur chaque instance, Ansible pose ensuite les adresses dédiées, l'accès aux
services sans IPv6 par NAT64, sshd, la console série, les outils de base, le
durcissement, l'espace d'échange, les mises à jour, les limites des
journaux, AppArmor, l'antivirus, le tunnel WireGuard, le pare-feu, Caddy,
Node.js et le déploiement de l'application
([deploiement/ansible.md](deploiement/ansible.md#ordre-des-rôles)).

L'application (Node.js) est servie derrière Caddy. Son code vient d'un dépôt
public : la machine le clone, le construit sous un compte dédié et le fait
tourner sous un autre, confiné ; aucun agent, aucun port ni aucun secret
n'est confié à la forge ([services/runner.md](services/runner.md)).

## Accès à une machine

| Accès | Usage | Authentification |
| --- | --- | --- |
| SSH par le tunnel WireGuard | cas courant, Ansible compris (`ssh_sources` vide) | clé SSH personnelle |
| SSH par l'adresse publique | machine neuve, dépannage (`ssh_sources` non vide) | clé SSH personnelle |
| Console série du fournisseur | secours, quand SSH ne répond plus | mot de passe du compte d'administration |

Voir [poste/acces.md](poste/acces.md).

## Limites actuelles

- IPv6 seul : la machine joint les services sans IPv6 (dont `github.com`)
  à travers un service DNS64/NAT64 public et gratuit, sans engagement de
  disponibilité, pour les seuls domaines de `network_nat64_domains` ; tout
  autre service en IPv4 seul lui reste injoignable
  ([reseau/nat64.md](reseau/nat64.md)).
- Les services Node.js, l'application comprise, sont arrêtés chaque
  dimanche entre 04:30 et le redémarrage qui suit 05:00 (heure de Paris) ;
  Caddy sert alors une page de maintenance, puis l'application est
  reconstruite au démarrage ([systeme/mises-a-jour.md](systeme/mises-a-jour.md#calendrier-des-tâches-planifiées)).
- Pas de sauvegarde du disque de l'instance, ni des données de
  l'application.
- La construction de l'application partage la mémoire de la machine avec le
  service ; un fichier d'échange amortit les pics
  ([systeme/swap.md](systeme/swap.md)).
- Une instance neuve ne fait tourner l'application qu'après un premier
  déploiement lancé à la demande.
- L'administration dépend du tunnel WireGuard : s'il ne monte plus, le seul
  accès restant est la console série du fournisseur.
- AppArmor en apprentissage pour les profils de service : rien n'est bloqué.
- Aucune alerte : un échec d'analyse antivirus ou de mise à jour ne se voit
  qu'en se connectant.
- State local : une seule personne applique, depuis le poste qui a le state.
