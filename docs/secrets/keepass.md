# KeePass : secrets de JollyPixel

Tous les secrets du projet sont dans une base KeePass (KDBX 4), ouverte par un
mot de passe maître **et** un fichier clé. Aucun n'est dans ce dépôt ni dans
le `.env`. Ce document ne contient aucune valeur.

Les commandes `kp-*` du poste sont décrites dans
[../poste/wsl.md](../poste/wsl.md#commandes-keepass-du-poste) ; la façon dont
le `.env` lit ces entrées est dans [env.md](env.md).

## Arborescence

Tout ce qui concerne l'organisation GitHub JollyPixel est sous le groupe racine
`JOLLYPIXEL`.

| Entrée | `UserName` | `Password` | Variable du `.env` |
| --- | --- | --- | --- |
| `JOLLYPIXEL/DEV/VPS/SCW/access` | nom de l'application IAM | clé d'accès du **projet** | `SCW_ACCESS_KEY` |
| `JOLLYPIXEL/DEV/VPS/SCW/secret` | nom de l'application IAM | clé secrète du **projet** | `SCW_SECRET_KEY` |
| `JOLLYPIXEL/DEV/VPS/SCW/organization` | nom de l'organisation | UUID de l'organisation | `SCW_DEFAULT_ORGANIZATION_ID` |
| `JOLLYPIXEL/DEV/VPS/SCW/project` | nom du projet | UUID du projet | `SCW_DEFAULT_PROJECT_ID` |
| `JOLLYPIXEL/ORG/TIER0/SCW/access` | titulaire | clé d'accès d'**organisation** | `SCW_ACCESS_KEY_ORG` |
| `JOLLYPIXEL/ORG/TIER0/SCW/secret` | titulaire | clé secrète d'**organisation** | `SCW_SECRET_KEY_ORG` |
| `JOLLYPIXEL/ORG/TIER0/SCW/organization` | nom de l'organisation | UUID de l'organisation | — |
| `JOLLYPIXEL/DEV/VPS/OS/admin` | compte d'administration | mot de passe du compte, pour la console série uniquement | `ADMIN_CONSOLE_PASSWORD` |
| `JOLLYPIXEL/DEV/VPS/APP/master` | libellé du secret | mot de passe maître de l'application, posé dans son environnement par le rôle `runner` | `APP_MASTER_PASSWORD` |
| `JOLLYPIXEL/DEV/VPS/APP/trusted-sign-in` | libellé | secret de la connexion de confiance, partagé par le studio et le portail de connexion ; 32 caractères au moins, tiré au hasard | `APP_TRUSTED_SIGN_IN_SECRET` |
| `JOLLYPIXEL/DEV/VPS/APP/gate-google-id` | libellé | identifiant du client OAuth Google du portail de connexion | `APP_GATE_GOOGLE_ID` |
| `JOLLYPIXEL/DEV/VPS/APP/gate-google-secret` | libellé | secret de ce client ; Google ne le réaffiche pas, le perdre impose d'en créer un autre | `APP_GATE_GOOGLE_SECRET` |
| `JOLLYPIXEL/DEV/VPS/APP/gate-github-id` | libellé | identifiant client de l'application OAuth GitHub du portail de connexion | `APP_GATE_GITHUB_ID` |
| `JOLLYPIXEL/DEV/VPS/APP/gate-github-secret` | libellé | secret client de cette application ; GitHub ne le réaffiche pas, le perdre impose d'en générer un autre | `APP_GATE_GITHUB_SECRET` |
| `JOLLYPIXEL/DEV/VPS/VPN/<pair>` | nom du pair | clé privée WireGuard du pair ; fichier de tunnel en pièce jointe | — |
| `JOLLYPIXEL/GIT/github` | login GitHub | jeton fine-grained limité au dépôt `infra` | `GITHUB_TOKEN` |
| `SSH/p384` (hors groupe) | login | phrase de passe de la clé SSH personnelle ; attribut `path` | `SSH_KEY_PASSPHRASE`, `SSH_KEY_PATH` |

Le mot de passe de console (`OS/admin`) doit compter au moins 16 caractères :
le rôle Ansible `console` refuse une valeur plus courte. Il en va de même
pour le mot de passe maître de l'application (`APP/master`) : le rôle
`runner` refuse tout secret de l'application de moins de 16 caractères
([../services/runner.md](../services/runner.md#secrets)).

## Conventions

- **Une entrée = une valeur**, dans `Password`. `UserName` porte un libellé,
  `Notes` le contexte.
- Groupes en **majuscules**, entrées en minuscules, sans espace ni accent.
- Groupe d'un projet : `<CLIENT>/<ENV>/<PROJET>`, désigné dans le `.env` par
  `KP_SPOKE`. Les références `kp-env` en dérivent : `"${KP_SPOKE}/SCW/secret"`.
- Un attribut personnalisé (`path`…) n'est pas protégé : il ne porte jamais un
  secret.

## Deux clés Scaleway

| Clé | Nature | Droits | Sert à |
| --- | --- | --- | --- |
| Projet (`DEV/VPS`) | application IAM `<projet>.opentofu`, créée par OpenTofu | jeux de permissions de `project.iam.permission_sets`, limités au projet | clés SSH, IP, security groups, instances |
| Organisation (`ORG/TIER0`) | clé personnelle d'un administrateur de l'organisation | ceux de son titulaire | créer le projet, l'application IAM, sa politique et sa clé ; enregistrements DNS dans le projet DNS commun |

La clé du projet est produite par OpenTofu : elle ne se saisit jamais à la
main. `scripts/kp-project-key` la lit dans le state et la range dans KeePass.
Ansible n'utilise aucune clé Scaleway : `scripts/ansible-spoke` les retire de
l'environnement.

## Gestes

Sauvegarder la base avant toute écriture (`cp -p`, suffixe daté).

```bash
kp ls -R -f JOLLYPIXEL                       # arborescence, sans valeur
kp show JOLLYPIXEL/GIT/github                # champs, mot de passe masqué
kp mkdir JOLLYPIXEL/<GROUPE>                 # nouveau groupe
kp add -p -u <libellé> JOLLYPIXEL/<GROUPE>/<entrée>    # valeur saisie sans écho
kp edit -p JOLLYPIXEL/<GROUPE>/<entrée>      # remplacer une valeur
```

Ne jamais passer une valeur en argument de commande, ni l'afficher pour la
vérifier : comparer par égalité ou par un appel d'API qui l'utilise.

## Ranger la clé du projet : `scripts/kp-project-key`

Le script :

1. retrouve la base et son fichier clé dans le `.env` du dépôt de préparation
   du poste, et le mot de passe maître dans le trousseau du noyau (base
   verrouillée : il s'arrête et demande `kp-unlock`) ;
2. lit `KP_SPOKE` dans le `.env` de ce dépôt, sans évaluer le reste du fichier ;
3. lit la sortie sensible `project_credentials` du state local ;
4. sauvegarde la base (`<base>.bak-<date>-<heure>`) ;
5. crée ou met à jour `${KP_SPOKE}/SCW/access`, `secret` et `project`, valeurs
   passées par l'entrée standard de `keepassxc-cli`, jamais affichées.

Le nom de l'application IAM, écrit dans `UserName`, est recalculé depuis
l'inventaire (`project.name`, sinon `<client>-<environment>-<application>`).

## Renouveler la clé du projet

```bash
scripts/tofu-spoke apply -replace=scaleway_iam_api_key.project
scripts/kp-project-key
scripts/tofu-spoke plan        # doit répondre « No changes »
```

## Renouveler la clé d'organisation ou le jeton GitHub

Créer la nouvelle valeur dans la console (Scaleway : IAM > Clés API ; GitHub :
Settings > Developer settings > Fine-grained tokens, limité au dépôt `infra`,
à faire approuver par l'organisation), la ranger avec `kp edit -p`, vérifier
par un `plan`, puis révoquer l'ancienne. Ce renouvellement est prévu à la
livraison, pas pendant le build.

## Ajouter ou changer un secret de l'application

Un secret de l'application suit le même chemin que `APP/master` :

1. une entrée sous `JOLLYPIXEL/DEV/VPS/APP/` (`kp add -p`, ou `kp edit -p`
   pour la remplacer) ;
2. pour un nouveau secret : une ligne dans le bloc `kp-env` du `.env` et de
   `.env.example` (`<VARIABLE>="${KP_SPOKE}/APP/<entrée>"`), et son nom de
   variable dans `vars.runner.secrets` de l'inventaire ;
3. `scripts/ansible-spoke site --diff --tags runner` : le fichier
   d'environnement du service est réécrit, le service redémarré.

Changer le mot de passe maître d'une application déjà en service peut
demander une opération propre à l'application (données chiffrées avec
l'ancien) : à vérifier auprès de son exploitant avant de remplacer la
valeur.

## Changer le mot de passe de console

Remplacer la valeur de `JOLLYPIXEL/DEV/VPS/OS/admin` (`kp edit -p`), puis
`scripts/ansible-spoke site --tags console`
([../systeme/ssh-console.md](../systeme/ssh-console.md#console-série)).
