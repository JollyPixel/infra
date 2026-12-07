# Le fichier `.env` et ce qu'en font les wrappers

Le `.env` est local au poste (droits 600, ignoré par git). Il ne contient
aucun secret : il porte des valeurs de convention et des **références**
KeePass, résolues à chaque chargement par `kp-env`. Son modèle versionné est
`.env.example`.

```bash
cp .env.example .env && chmod 600 .env   # compléter les <valeurs>
```

## Variables

| Variable | Origine | Usage |
| --- | --- | --- |
| `MAIL`, `USER_ID` | à compléter : adresse `noreply` GitHub et login | identité Git (`GIT_AUTHOR_*`, `GIT_COMMITTER_*`) |
| `CLIENT`, `SPOKE_ENV`, `SPOKE_PROJECT` | convention | composent `KP_SPOKE` |
| `KP_SPOKE` | `${CLIENT}/${SPOKE_ENV}/${SPOKE_PROJECT}` | groupe KeePass du projet ; sel de l'empreinte du mot de passe de console |
| `GITHUB_OWNER`, `GITHUB_REPOSITORY` | convention | dépôt GitHub |
| `SCW_DEFAULT_REGION`, `SCW_DEFAULT_ZONE` | convention | retirées par `scripts/tofu-spoke` : la région et la zone viennent de l'inventaire |
| `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` | KeePass `${KP_SPOKE}/SCW/access`, `secret` | clé du projet |
| `SCW_DEFAULT_ORGANIZATION_ID` | KeePass `${KP_SPOKE}/SCW/organization` | exigée par `scripts/tofu-spoke`, laissée dans l'environnement d'OpenTofu |
| `SCW_DEFAULT_PROJECT_ID` | KeePass `${KP_SPOKE}/SCW/project` | retirée par `scripts/tofu-spoke` |
| `SCW_ACCESS_KEY_ORG`, `SCW_SECRET_KEY_ORG` | KeePass `${CLIENT}/ORG/TIER0/SCW/access`, `secret` | clé d'organisation |
| `GITHUB_TOKEN` | KeePass `${CLIENT}/GIT/github` | retiré par les deux wrappers |
| `SSH_KEY_PATH` | KeePass `SSH/p384`, attribut `path` | clé privée qu'utilise Ansible |
| `SSH_KEY_PASSPHRASE` | KeePass `SSH/p384` | retirée par les deux wrappers (l'agent porte déjà la clé) |
| `ADMIN_CONSOLE_PASSWORD` | KeePass `${KP_SPOKE}/OS/admin` | mot de passe de console : empreinte pour OpenTofu, valeur pour le rôle `console` |
| `APP_MASTER_PASSWORD` | KeePass `${KP_SPOKE}/APP/master` | mot de passe maître de l'application ; désigné par `vars.runner.secrets`, lu par le rôle `runner` ([../services/runner.md](../services/runner.md#secrets)) |
| `APP_TRUSTED_SIGN_IN_SECRET` | KeePass `${KP_SPOKE}/APP/trusted-sign-in` | secret partagé par le studio et le portail de connexion (route de connexion de confiance) ; désigné deux fois dans `vars.runner` ([../services/runner.md](../services/runner.md#services-compagnons)) |
| `APP_GATE_GOOGLE_ID`, `APP_GATE_GOOGLE_SECRET` | KeePass `${KP_SPOKE}/APP/gate-google-id`, `gate-google-secret` | client OAuth Google du portail de connexion |
| `APP_GATE_GITHUB_ID`, `APP_GATE_GITHUB_SECRET` | KeePass `${KP_SPOKE}/APP/gate-github-id`, `gate-github-secret` | application OAuth GitHub du portail de connexion ([../services/runner.md](../services/runner.md#connexion-par-github)) |
| `SSH_USER` | à compléter : `admin_user.name` de l'inventaire | compte de connexion |
| `SSH_STRICT_HOST_KEY_CHECKING` | `accept-new` | option SSH d'Ansible |
| `SSH_ACCESS` | `tunnel` ou `public` | chemin attendu vers SSH, pour le contrôle préalable d'`ansible-spoke` ([../poste/acces.md](../poste/acces.md)) |

## Le bloc `kp-env`

Toutes les références KeePass sont lues par **un seul** `eval "$(kp-env …)"` :
une ouverture de la base, tout ou rien. Le bloc a des contraintes de forme :
une variable par ligne, aucun commentaire ni ligne vide à l'intérieur, `)"`
seul sur sa ligne. Sans attribut, c'est le mot de passe de l'entrée qui est lu.

Juste après, une garde interrompt le chargement si `SCW_SECRET_KEY` est vide
(base verrouillée ou entrée renommée).

## Ce que garde chaque wrapper

| Variable | `scripts/tofu-spoke` | `scripts/ansible-spoke` |
| --- | --- | --- |
| clés Scaleway (`SCW_ACCESS_KEY*`, `SCW_SECRET_KEY*`) | converties en variables OpenTofu éphémères, puis retirées | retirées |
| `ADMIN_CONSOLE_PASSWORD` | converti en empreinte SHA-512 (`TF_VAR_admin_password_hash`), puis retiré | gardé : le rôle `console` le lit |
| `APP_MASTER_PASSWORD` | retiré : OpenTofu n'en a pas l'usage | gardé : le rôle `runner` le lit |
| `GITHUB_TOKEN`, `SSH_KEY_PASSPHRASE` | retirés | retirés |
| `SCW_PROFILE`, `SCW_DEFAULT_PROJECT_ID`, `SCW_DEFAULT_REGION`, `SCW_DEFAULT_ZONE` | retirés ; `SCW_CONFIG_PATH` pointe vers un fichier qui doit rester inexistant, pour neutraliser le profil de la CLI `scw` | inchangés |
| `SSH_KEY_PATH`, `SSH_ACCESS`, `SSH_STRICT_HOST_KEY_CHECKING` | inutilisés | utilisés |

Le détail de chaque wrapper est dans
[../deploiement/opentofu.md](../deploiement/opentofu.md#le-wrapper-scriptstofu-spoke)
et [../deploiement/ansible.md](../deploiement/ansible.md#le-wrapper-scriptsansible-spoke).

## Règles

- Ne jamais afficher l'environnement chargé (`env`, `set`) : il contient les
  secrets.
- Ne jamais lancer `tofu` dans un shell qui a sourcé le `.env` : le provider
  Scaleway ferait primer les `SCW_*` exportées sur son bloc de configuration,
  et la mauvaise clé servirait. Toujours passer par `scripts/tofu-spoke`.
- Une nouvelle variable s'ajoute au `.env` et à `.env.example`. Un nouveau
  secret de l'application s'ajoute aussi à la liste des variables que
  `scripts/tofu-spoke` retire (`unset`), pour ne pas le laisser dans
  l'environnement d'OpenTofu ; `scripts/ansible-spoke` le garde tant qu'il
  ne figure pas dans sa propre liste.
