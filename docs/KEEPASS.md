# KeePass : secrets de JollyPixel

Tous les secrets du projet sont dans une base KeePass (KDBX 4), ouverte par un
mot de passe maître **et** un fichier clé. Aucun n'est dans ce dépôt ni dans
le `.env`. Ce document ne contient aucune valeur.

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
| `JOLLYPIXEL/DEV/VPS/VPN/<pair>` | nom du pair | clé privée WireGuard du pair ; fichier de tunnel en pièce jointe | — |
| `JOLLYPIXEL/GIT/github` | login GitHub | jeton fine-grained limité au dépôt `infra` | `GITHUB_TOKEN` |
| `SSH/p384` (hors groupe) | login | phrase de passe de la clé SSH personnelle ; attribut `path` | `SSH_KEY_PASSPHRASE`, `SSH_KEY_PATH` |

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
| Projet (`DEV/VPS`) | application IAM `<projet>.opentofu`, créée par OpenTofu | jeux de permissions de `project.iam.permission_sets`, limités au projet | clés SSH, IP, security groups, instances ; Ansible |
| Organisation (`ORG/TIER0`) | clé personnelle d'un administrateur de l'organisation | ceux de son titulaire | créer le projet, l'application IAM, sa politique et sa clé |

La clé du projet est produite par OpenTofu : elle ne se saisit jamais à la
main. `scripts/kp-project-key` la lit dans le state et la range dans KeePass.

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
par un `plan`, puis révoquer l'ancienne.
