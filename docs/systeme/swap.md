# Espace d'échange : rôle `swap`

Le rôle `swap` pose un espace d'échange en **fichier** sur le disque local.
Sans lui, une construction de l'application ou un pic de mémoire fait tuer un
service par le noyau (manque de mémoire) ; avec lui, le noyau déborde sur le
disque, plus lentement, mais sans rien tuer.

Le rôle est joué juste après `hardening`.

## Pourquoi un fichier

La machine n'utilise pas LVM : son disque local ne porte qu'une seule
partition, la racine. Une partition d'échange imposerait de repartitionner ;
un fichier se crée, s'agrandit ou se réduit sans toucher au disque.

## Variables

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `swap_file` | `/swapfile` | chemin du fichier d'échange |
| `swap_size_mb` | `2048` | taille du fichier, en Mo |
| `swap_swappiness` | `10` | `vm.swappiness` : le noyau n'échange que sous pression, la mémoire vive reste préférée |

Aucune donnée de l'inventaire : changer la taille revient à modifier
`ansible/roles/swap/defaults/main.yml`.

## Ce que fait le rôle

1. compare la taille du fichier existant à `swap_size_mb` ; si elle diffère,
   le retire du service (`swapoff`) ;
2. crée le fichier (`dd`, rempli de zéros) s'il manque ou n'a pas la bonne
   taille, puis le formate (`mkswap`) ;
3. lui donne les droits `root:root`, `0600` ;
4. le déclare dans `/etc/fstab` (`<fichier> none swap sw 0 0`) : il est
   réactivé à chaque démarrage ;
5. l'active (`swapon`) s'il ne l'est pas déjà ;
6. écrit `vm.swappiness` dans `/etc/sysctl.d/81-swap.conf`, appliqué par
   `sysctl --system` en cas de changement.

## Appliquer et vérifier

```bash
scripts/ansible-spoke site --diff --tags swap
```

Sur la machine :

```bash
swapon --show
free -h
sysctl vm.swappiness
```

## Pièges

- **Changer la taille** recrée le fichier : `swapoff` doit pouvoir rapatrier
  en mémoire vive ce qui est échangé. Sur une machine déjà sous pression,
  appliquer le changement à un moment calme.
- Le fichier prend sa taille sur la partition racine, comme les versions de
  l'application ([../services/runner.md](../services/runner.md#limites)).
- L'échange ralentit tout ce qu'il touche : il évite qu'un service soit tué,
  il ne remplace pas de la mémoire vive. Une machine qui échange en
  permanence demande une gamme plus grande.
