# Déploiement de l'application : rôle `runner`

Le rôle `runner` déploie une application Node.js par **déploiement tiré** :
la machine va elle-même chercher le code de l'application sur sa forge, le
construit dans un dossier neuf, puis bascule sur la nouvelle version. Le rôle
pose les comptes, les dossiers, les scripts et les unités systemd ; il ne
construit rien lui-même.

Il est joué en dernier, et seulement si l'instance déclare `vars.runner`.
Dans ce document, `<application>` désigne `vars.runner.name`.

## Principe

Rien n'entre de l'extérieur :

- **aucun agent** de forge ne tourne sur la machine ;
- **aucun port** n'est ouvert pour le déploiement : la machine sort vers la
  forge (clonage HTTPS d'un dépôt public), personne ne la joint ;
- **aucun secret dans le dépôt de code** ni dans la forge : les secrets de
  l'application partent du poste d'administration (KeePass) et ne sont
  posés que sur la machine.

**Pourquoi pas un runner auto-hébergé de la forge.** Le dépôt de
l'application est public. Un runner auto-hébergé rattaché à un dépôt public
exécute du code que n'importe qui peut proposer (une demande de fusion depuis
une copie du dépôt suffit à déclencher un flux), sur la machine qui sert
l'application et détient ses secrets. Il faudrait aussi lui laisser un jeton
de la forge et une connexion permanente vers elle. Le déploiement tiré ne
construit que la branche choisie, au moment choisi, sans jeton.

## Deux comptes

| Compte | Nom | Possède | Peut |
| --- | --- | --- | --- |
| Construction | `<application>-build` | le code : `/opt/<application>` (dépôt, versions, pnpm, dossier personnel) | cloner, installer les dépendances, construire, basculer le lien `current` |
| Exécution | `<application>` | les données : `/var/lib/<application>` | lire le code, écrire dans ses données |
| Exécution d'un compagnon | `<application>-<service>` | ses données : `/var/lib/<application>-<service>` | lire le code, écrire dans ses données |

Chaque [service compagnon](#services-compagnons) a son propre compte
d'exécution : il ne lit ni n'écrit les données du service principal, ni
celles d'un autre compagnon.

Tous sont des comptes système, sans shell (`/usr/sbin/nologin`) ni mot
de passe. Le code est en `0755` au compte de construction : le service le
lit mais ne peut pas le réécrire. **Une application compromise ne peut pas
modifier son propre code**, ni ce qui s'exécutera au démarrage suivant.

## Arborescence

| Chemin | Propriétaire, droits | Contenu |
| --- | --- | --- |
| `/opt/<application>/repo.git` | construction | copie nue (`--bare`) du dépôt de code |
| `/opt/<application>/releases/<commit>/` | construction | une version : arbre de travail Git du commit, dépendances, construction ; marqueur `.built` quand elle est complète |
| `/opt/<application>/current` | construction | lien vers la version en service |
| `/opt/<application>/pnpm` | construction, `0755` | pnpm installé à la version demandée par le dépôt |
| `/opt/<application>/home` | construction, `0700` | dossier personnel du compte de construction (caches) |
| `/opt/<application>/build.sh` | `root:<application>-build`, `0750` | script de construction |
| `/usr/local/sbin/<application>-deploy` | `root:root`, `0750` | commande de déploiement |
| `/var/lib/<application>/` et ses sous-dossiers | exécution, `0750` | données de l'application |
| `/etc/<application>/<application>.env` | `root:root`, `0600` | environnement du service, secrets compris ; lu par systemd, pas par le service |
| `/etc/systemd/system/<application>.service` | root | service de l'application |
| `/etc/systemd/system/<application>-deploy.service`, `.timer` | root | déploiement et son minuteur |
| `/etc/apparmor.d/<application>` | root | profil AppArmor du service |

## Données : `vars.runner`

Lu sous `services.runner` (`runner_config`).

| Clé | Défaut | Rôle |
| --- | --- | --- |
| `name` | — | nom de l'application : service, comptes, dossiers ; minuscules, chiffres et tirets, commence par une lettre, 2 à 31 caractères |
| `repository` | — | URL de clonage, en `https://` (dépôt public, sans jeton) |
| `branch` | `main` | branche déployée |
| `build` | vide | commandes de construction, jouées dans l'ordre dans le dossier de la version, sous le compte de construction |
| `workdir` | `.` | dossier de travail du service, relatif à la version |
| `start` | — | arguments passés à Node.js pour démarrer le service (`node <start>`) |
| `environment` | vide | variables d'environnement **non secrètes** du service |
| `secrets` | vide | variables **secrètes** du service : clé = nom de la variable dans le service ; valeur = **nom** d'une variable d'environnement du poste (`.env`, lue dans KeePass), jamais la valeur |
| `data_dirs` | vide | dossiers de données, relatifs à `/var/lib/<application>` |
| `services` | vide | [services compagnons](#services-compagnons), lancés depuis la même version |

`name`, `repository` et `start` sont obligatoires : le rôle s'arrête sinon.

Pour publier l'application, trois blocs de l'inventaire se répondent :

- `vars.runner.environment` donne l'adresse d'écoute du service (le modèle
  écrit `HOST` à `127.0.0.1` et `PORT` à `3000`) ;
- `vars.caddy.sites[].upstream` désigne la même adresse
  ([caddy.md](caddy.md)) ;
- `vars.nvm.services` contient `<application>.service`, pour que la mise à
  jour de Node.js l'arrête ([nodejs.md](nodejs.md#données)).

## Secrets

Un secret du service ne figure ni dans l'inventaire, ni dans le dépôt de
code : `vars.runner.secrets` ne porte que le **nom** d'une variable du `.env`
du poste. Celle-ci est lue dans KeePass par le bloc `kp-env`, comme les
autres secrets ([../secrets/env.md](../secrets/env.md)) ; par exemple
`APP_MASTER_PASSWORD`, entrée `${KP_SPOKE}/APP/master`
([../secrets/keepass.md](../secrets/keepass.md)). `scripts/ansible-spoke`
la garde dans l'environnement ; `scripts/tofu-spoke` la retire.

Sur le poste, avant toute écriture, le rôle vérifie que chaque variable
désignée existe et compte **au moins 16 caractères** ; sinon il s'arrête.
Il écrit ensuite `/etc/<application>/<application>.env` (`0600`, root) :
variables de `environment`, puis valeurs des secrets. La tâche est en
`no_log` : aucune valeur dans la sortie d'Ansible ni dans `--diff`.

**Le service ne démarre jamais sans son fichier d'environnement** : l'unité
porte `ConditionPathExists=/etc/<application>/<application>.env`, et le
fichier n'est posé qu'une fois tous les secrets contrôlés.

Changer un secret : remplacer la valeur dans KeePass (`kp edit -p`), puis
`scripts/ansible-spoke site --diff --tags runner`. Le fichier est réécrit et
le service redémarré s'il tournait.

## Services compagnons

Une application peut lancer plusieurs processus Node.js depuis la **même
version** : même dépôt, même construction, même bascule. Par exemple le
studio et son portail de connexion (`gate`). Chaque entrée de
`vars.runner.services` décrit un compagnon :

| Clé | Défaut | Rôle |
| --- | --- | --- |
| `name` | — | nom court ; le service, son compte et son dossier de données s'appellent `<application>-<name>` (31 caractères au plus en tout ; ni `build`, ni `deploy`) |
| `workdir` | `.` | dossier de travail, relatif à la version |
| `start` | — | arguments passés à Node.js |
| `environment` | vide | variables non secrètes |
| `secrets` | vide | variables secrètes, comme `vars.runner.secrets` : valeur = nom d'une variable du `.env` du poste |
| `data_dirs` | vide | dossiers de données, relatifs à `/var/lib/<application>-<name>` |
| `memory_max` | vide | `MemoryMax` du compagnon |

Pour chaque compagnon, le rôle pose : un compte d'exécution,
`/var/lib/<application>-<name>`, `/etc/<application>/<application>-<name>.env`
(`0600`, root), l'unité `<application>-<name>.service` et un profil
AppArmor du même nom, sur le modèle du service principal (même
confinement, [plus bas](#confinement-du-service)). Le déploiement les
démarre ou les redémarre avec le service principal ; une défaillance de l'un
d'eux met le déploiement en échec, sans retour arrière de la version.

Les commandes de construction de `vars.runner.build` doivent aussi
construire ce dont les compagnons ont besoin. Ajouter chaque compagnon à
`vars.nvm.services`, pour que la mise à jour de Node.js l'arrête.

Exemple : le portail de connexion du studio. Il écoute sur `127.0.0.1:3100`,
Caddy lui relaie `/_gate/*` ([caddy.md](caddy.md#portail-de-connexion)), et
il partage avec le studio le secret de la connexion de confiance
(`JOLLY_TRUSTED_SIGN_IN_SECRET`), désigné dans les deux `secrets` par la
même variable du poste :

```json
"build": [
  "pnpm install --frozen-lockfile",
  "pnpm --filter @jolly-pixel/studio run build:deps",
  "pnpm --filter @jolly-pixel/studio run build:hosted",
  "pnpm --filter @jolly-pixel/gate run build"
],
"secrets": {
  "JOLLY_MASTER_PASSWORD": "APP_MASTER_PASSWORD",
  "JOLLY_TRUSTED_SIGN_IN_SECRET": "APP_TRUSTED_SIGN_IN_SECRET"
},
"services": [
  {
    "name": "gate",
    "workdir": "packages/gate",
    "start": "src/start.ts",
    "environment": {
      "JOLLY_GATE_HOST": "127.0.0.1",
      "JOLLY_GATE_PORT": "3100",
      "JOLLY_GATE_PUBLIC_URL": "https://<nom DNS du site>",
      "JOLLY_GATE_STUDIO_URL": "http://127.0.0.1:3000/",
      "JOLLY_GATE_DATABASE": "/var/lib/<application>-gate/identities.db",
      "JOLLY_GATE_TRUST_PROXY": "127.0.0.1,::1",
      "JOLLY_GATE_TERMS_URL": "/legal/cgu.pdf",
      "JOLLY_GATE_PRIVACY_URL": "/legal/rgpd.pdf"
    },
    "secrets": {
      "JOLLY_TRUSTED_SIGN_IN_SECRET": "APP_TRUSTED_SIGN_IN_SECRET",
      "JOLLY_GATE_GOOGLE_CLIENT_ID": "APP_GATE_GOOGLE_ID",
      "JOLLY_GATE_GOOGLE_CLIENT_SECRET": "APP_GATE_GOOGLE_SECRET",
      "JOLLY_GATE_GITHUB_CLIENT_ID": "APP_GATE_GITHUB_ID",
      "JOLLY_GATE_GITHUB_CLIENT_SECRET": "APP_GATE_GITHUB_SECRET"
    }
  }
]
```

`JOLLY_GATE_TRUST_PROXY` désigne Caddy, pour que la limite de requêtes
compte par visiteur et non pour le seul relais. Côté studio,
`JOLLY_TRUST_PROXY` doit déjà inclure `127.0.0.1` (Caddy et le portail).
Un fournisseur n'apparaît sur la page de connexion que si ses deux variables
sont fournies. Les adresses de retour à déclarer chez chaque fournisseur :
`https://<nom DNS du site>/_gate/google/callback` et
`https://<nom DNS du site>/_gate/github/callback`.

### Connexion par GitHub

Le portail utilise une **OAuth App** GitHub (pas une GitHub App), possédée
par l'organisation plutôt que par un compte personnel : elle survit au
départ d'un membre et se gère par les propriétaires de l'organisation.

1. GitHub, organisation : *Settings* > *Developer settings* > *OAuth Apps* >
   *New Org OAuth App* (droit de propriétaire de l'organisation requis).
2. Renseigner :
   - *Application name* : le nom affiché à l'utilisateur sur l'écran
     d'autorisation de GitHub ;
   - *Homepage URL* : `https://<nom DNS du site>` ;
   - *Authorization callback URL* :
     `https://<nom DNS du site>/_gate/github/callback`, exactement ;
   - *Enable Device Flow* : décoché.
3. *Register application*, puis, sur la page de l'application :
   *Generate a new client secret*. GitHub ne l'affiche qu'une fois.
4. Ranger les deux valeurs dans KeePass, sans les copier ailleurs :
   `APP/gate-github-id` (*Client ID*) et `APP/gate-github-secret`
   (*Client secret*), en mot de passe de chaque entrée ([../secrets/keepass.md](../secrets/keepass.md)).
   `kp add -p` ne convient pas : il lit déjà le mot de passe maître de la
   base sur son entrée standard. Passer par KeePassXC, enregistrer la base,
   puis la fermer avant de relancer les scripts.
5. Ajouter les deux lignes au bloc `kp-env` du `.env`
   (`APP_GATE_GITHUB_ID`, `APP_GATE_GITHUB_SECRET`, comme dans
   `.env.example`) seulement une fois les entrées créées : une référence
   absente interrompt tout le chargement du `.env`.
6. Ajouter les deux variables aux `secrets` du compagnon `gate` de
   l'inventaire (exemple ci-dessus), puis `scripts/tofu-spoke plan` et
   `apply`, et `scripts/ansible-spoke site --diff --tags runner` (`--check`
   d'abord). Le fichier d'environnement du portail est réécrit et le portail
   redémarré ; aucun déploiement de code n'est nécessaire.
7. Vérifier : `https://<nom DNS du site>/_gate/` propose GitHub, et
   `curl -6 -s -o /dev/null -w '%{redirect_url}\n' 'https://<nom DNS du site>/_gate/github/start?next=%2F'`
   renvoie vers `github.com/login/oauth/authorize` avec la bonne adresse de
   retour.

#### Passer à l'application de l'organisation

L'écran d'autorisation de GitHub affiche le propriétaire de l'application
(« *JollyPixel Studio* by … ») et le nom de son compte sur le bouton
(« Authorize … »). Une application créée depuis un compte personnel expose
donc ce compte à chaque connexion, et dépend de lui pour sa gestion. La cible
est une application **de l'organisation**, créée directement par
*New Org OAuth App* ; une application personnelle ne se transfère pas, elle
se remplace.

1. Créer l'application de l'organisation : étapes 1 à 3 ci-dessus, mêmes
   nom, page d'accueil et adresse de retour. Elle reçoit son propre
   *Client ID* et son propre *Client secret*.
2. Remplacer les deux valeurs dans KeePass, dans les **mêmes entrées**
   (`APP/gate-github-id`, `APP/gate-github-secret`) : ni le `.env`, ni
   l'inventaire, ni OpenTofu ne changent. Avec l'outil `kp-put` du poste
   (valeur lue sans écho, jamais affichée) :

   ```bash
   read -rs v && printf '%s' "$v" | kp-put JOLLYPIXEL/DEV/VPS/APP/gate-github-id; unset v
   read -rs v && printf '%s' "$v" | kp-put JOLLYPIXEL/DEV/VPS/APP/gate-github-secret; unset v
   ```

   Sinon, par KeePassXC (enregistrer, puis fermer la base).
3. Vérifier sur le poste que les nouvelles valeurs sont lues (longueurs
   seulement) : `scripts/ansible-spoke` relit le `.env` à chaque passage.
4. `scripts/ansible-spoke site --check --diff --tags runner` : une seule
   modification attendue, le fichier d'environnement du portail (masquée,
   `no_log`). Puis le même passage sans `--check` : le portail redémarre,
   le studio n'est pas touché.
5. Vérifier :
   - la redirection de `/_gate/github/start` (étape 7 ci-dessus) porte le
     nouveau `client_id` ;
   - dans une fenêtre privée, l'écran d'autorisation affiche
     l'organisation (« by JollyPixel », « Authorize JollyPixel ») ;
   - la connexion aboutit au studio.
6. Supprimer l'ancienne application (son propriétaire, sur la page de
   l'application : *Delete application*). Son secret est révoqué du même
   coup.

Les comptes déjà liés à GitHub le restent : le portail les reconnaît par
l'identifiant numérique du compte GitHub, le même quelle que soit
l'application. Chacun autorise simplement la nouvelle application à sa
prochaine connexion par GitHub. Une connexion commencée avec l'ancienne
application juste avant le redémarrage du portail échoue au retour de
GitHub : il suffit de recommencer depuis la page de connexion.

Le portail demande les portées `read:user` et `user:email` : le profil
public et les adresses de courriel, dont il ne garde que celles que GitHub
dit vérifiées (pour les invitations liées à une adresse). Il n'obtient aucun
accès aux dépôts ni à l'organisation. La politique d'accès des applications
tierces de l'organisation ne concerne que ses propres ressources : elle ne
bloque pas la connexion au studio.

## Variables du rôle

Hors inventaire, dans `ansible/roles/runner/defaults/main.yml`.

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `runner_releases_keep` | `2` | versions construites gardées sur le disque, la version en service comprise |
| `runner_timeout` | `45min` | durée maximale d'un déploiement lancé par l'unité (clonage, dépendances, construction) |
| `runner_memory_max` | vide | `MemoryMax` du service ; vide : pas de limite |
| `runner_on_boot` | `true` | déploiement à chaque démarrage de l'OS |
| `runner_boot_delay` | `30s` | délai entre le démarrage et le déploiement |
| `runner_timer_enabled` | `false` | déploiement périodique |
| `runner_timer_calendar` | `*-*-* 06:30:00` | échéance du minuteur (format `OnCalendar`, sans fuseau) |
| `runner_timer_timezone` | `Europe/Paris` | fuseau ajouté à l'échéance |
| `runner_node_bin` | `/srv/node/current/bin` | Node.js, toujours par le lien stable du rôle `nvm` |

## Ce que fait le rôle

1. contrôle `vars.runner`, puis les secrets sur le poste ;
2. crée les deux comptes et les dossiers (code, données, configuration) ;
3. écrit le fichier d'environnement ;
4. pose `build.sh` et `/usr/local/sbin/<application>-deploy`, contrôlés par
   `bash -n` ;
5. pose le profil AppArmor `<application>` par `apparmor` /
   `tasks_from: profile` ([../systeme/apparmor.md](../systeme/apparmor.md)) ;
6. pose les trois unités et recharge systemd ; un changement du fichier
   d'environnement ou des unités redémarre le service **s'il tourne**
   (`systemctl try-restart`) ;
7. **n'active pas** `<application>.service` au démarrage : c'est le
   déploiement qui le démarre (il est activé seulement si `runner_on_boot`
   est faux) ;
8. active ou non `<application>-deploy.service` au démarrage
   (`runner_on_boot`), et le minuteur (`runner_timer_enabled`) ;
9. affiche la version en service, ou la commande du premier déploiement.

## Déclenchements

| Déclenchement | Comment | Par défaut |
| --- | --- | --- |
| Démarrage de l'OS | `<application>-deploy-boot.timer` (`OnBootSec`, `runner_boot_delay`) | actif |
| À la demande | `sudo systemctl start <application>-deploy` | — |
| Minuteur | `<application>-deploy.timer`, chaque jour à 06:30 (Paris) | posé, **désactivé** |

**Au démarrage de l'OS**, l'application ne démarre pas d'elle-même : Caddy
sert la page de maintenance. Le déploiement cherche la dernière version de la
branche, la construit si elle a changé, puis démarre le service : la nouvelle
version, ou la version en place si rien n'a changé. Si la mise à niveau
échoue (forge injoignable, construction en erreur), la version en place est
démarrée quand même, et le déploiement se termine en échec dans le journal.
Le déploiement est lancé par un minuteur, 30 secondes après le démarrage
(`runner_boot_delay`), et non par la cible de démarrage : le démarrage de
l'OS n'attend pas la fin de la construction.
La page de maintenance reste donc affichée après un démarrage : environ
1 minute quand la version n'a pas changé, 3 à 4 minutes quand il faut
construire. Un redémarrage pendant le délai annule le déploiement de ce
démarrage-là, et l'application reste arrêtée jusqu'au démarrage suivant ou à
un déploiement à la demande.

**À la demande**, `sudo systemctl start <application>-deploy` rend la main à
la fin du déploiement (jusqu'à `runner_timeout`).

**Le minuteur** est posé mais désactivé. Pour l'activer, passer
`runner_timer_enabled` à `true` (et au besoin changer
`runner_timer_calendar`) dans `ansible/roles/runner/defaults/main.yml`, puis
`scripts/ansible-spoke site --diff --tags runner`. Pas de rattrapage
(`Persistent=false`). Garder l'échéance hors de la fenêtre du dimanche
(04:30 à 05:00) : la mise à jour de Node.js arrête tout processus Node.js,
construction comprise.

Deux déploiements ne se chevauchent jamais : la commande prend un verrou
(`/run/<application>-deploy.lock`) et s'arrête si un autre est en cours.

## Déroulé d'un déploiement

`/usr/local/sbin/<application>-deploy`, en root :

1. prend le verrou ;
2. note la version en service, puis lance `build.sh` sous le compte de
   construction (`runuser`) ;

`build.sh`, sous le compte de construction :

1. clone le dépôt en copie nue au premier passage, puis récupère toutes ses
   branches (`git fetch --prune`) ;
2. résout la référence demandée (la branche `vars.runner.branch` par défaut)
   en un commit ;
3. **si ce commit est déjà construit et en service, s'arrête** : rien à
   faire ;
4. retire une version de ce commit restée incomplète (sans marqueur
   `.built`, construction interrompue), puis crée l'arbre de travail
   `releases/<commit>` ;
5. si le `package.json` du dépôt demande pnpm (champ `packageManager`) à une
   version différente de celle en place, installe cette version dans
   `/opt/<application>/pnpm`, depuis le registre npm ;
6. joue les commandes de `vars.runner.build`, dans l'ordre (`CI=true`) ;
   **la première en échec arrête tout**, sans bascule ;
7. pose le marqueur `.built`, puis **bascule** le lien `current` d'un seul
   geste (lien temporaire puis `mv -T`) ;
8. retire les anciennes versions ([plus bas](#nettoyage-des-anciennes-versions)).

Puis, de retour dans la commande de déploiement : si la version en service a
changé, ou si le service ne tourne pas, `systemctl restart
<application>.service` ; sinon rien.

La version en service n'est jamais touchée pendant la construction. Un
déploiement en échec laisse l'application sur la version précédente, et
l'unité de déploiement en échec (`systemctl --failed`).

## Suivre un déploiement

```bash
journalctl -u <application>-deploy            # déploiements lancés par l'unité
journalctl -u <application>-deploy -b         # celui du démarrage en cours
journalctl -u <application>                   # le service lui-même
systemctl status <application> <application>-deploy
readlink /opt/<application>/current           # commit en service
systemctl list-timers <application>-deploy.timer
```

## Déployer un commit précis

La commande de déploiement accepte une branche ou un commit en argument, et
le transmet à `build.sh` :

```bash
sudo <application>-deploy <commit>      # ou <branche>
```

Le commit doit être connu de la copie du dépôt après la récupération des
branches : un commit d'une branche de la forge, désigné par son empreinte
complète ou abrégée. Le déroulé est le même qu'à l'ordinaire.

Lancée ainsi, la commande s'exécute dans la session de l'administrateur, pas
dans l'unité : sa sortie s'affiche dans le terminal (pas sous
`<application>-deploy` dans le journal), sans limite de durée. Le verrou est
le même : elle refuse de démarrer pendant un déploiement de l'unité, et
inversement. `sudo systemctl start <application>-deploy` ne prend aucun
argument : il déploie toujours la branche.

**Un commit précis ne tient que jusqu'au déploiement suivant** : au
démarrage de l'OS (chaque dimanche après la mise à jour) ou à l'échéance du
minuteur, c'est de nouveau la dernière version de la branche qui est
déployée. Pour qu'il tienne, corriger la branche dans le dépôt de code, ou
passer `runner_on_boot` à `false` le temps nécessaire.

## Retour arrière

La version précédente reste sur le disque (`runner_releases_keep: 2`) :

```bash
ls -1t /opt/<application>/releases/            # commits construits
sudo <application>-deploy <commit précédent>
```

Le dossier de la version existe déjà : il n'est pas recloné, mais les
commandes de construction sont rejouées dedans avant la bascule. Le retour
arrière n'est donc pas instantané, et demande la forge et le registre npm
joignables. Comme pour tout commit précis, le déploiement suivant revient à
la tête de la branche.

## Nettoyage des anciennes versions

Après chaque bascule, `build.sh` garde les `runner_releases_keep` dossiers
de `releases/` les plus récents (date de modification) et retire les autres
(arbre de travail Git, puis dossier), sans jamais retirer la version qui
vient d'être mise en service. La copie nue du dépôt, pnpm et les caches du
compte de construction restent.

## Confinement du service

`<application>.service`, et de même chaque `<application>-<name>.service`
(son propre compte, ses propres données) :

| Option | Effet |
| --- | --- |
| `User=`, `Group=` `<application>` | compte d'exécution, sans privilège |
| `NoNewPrivileges=true`, `RestrictSUIDSGID=true` | aucun gain de privilège |
| `ProtectSystem=strict`, `ReadWritePaths=/var/lib/<application>` | tout le système en lecture seule, sauf les données |
| `ProtectHome=true` | dossiers personnels invisibles |
| `PrivateTmp=true`, `PrivateDevices=true` | `/tmp` et `/dev` propres au service |
| `ProtectKernelTunables=true`, `ProtectKernelModules=true`, `ProtectControlGroups=true` | paramètres du noyau, modules et cgroups intouchables |
| `LockPersonality=true` | pas de changement de personnalité d'exécution |
| `MemoryMax=` | seulement si `runner_memory_max` est renseigné |
| `AppArmorProfile=-<application>` | profil AppArmor attaché par l'unité |
| `Restart=on-failure`, `RestartSec=5s` | relance après une défaillance |
| `ConditionPathExists=` | pas de démarrage sans version construite ni sans fichier d'environnement |

Le service reçoit `NODE_ENV=production` et lance
`/srv/node/current/bin/node <start>` depuis
`/opt/<application>/current/<workdir>`.

**Profil AppArmor.** Le profil `<application>` est un profil nommé, sans
chemin d'exécutable : il n'est pas appliqué à Node.js en général (la
construction et nvm n'y sont pas soumis), seulement au service, qui
l'attache par `AppArmorProfile=` (le `-` ignore un profil absent). Il porte
`attach_disconnected`, suit `apparmor_mode` (apprentissage par défaut) et
autorise : le réseau IPv4 et IPv6, Node.js (`/srv/node`) et les versions en
lecture et projection, le lien `current`, les données et `/tmp` en écriture
avec verrous, et quelques lectures de `/proc`, `/sys` et
`/etc/machine-id`.

Le déploiement, lui, n'est pas confiné : il tourne en root, puis sous le
compte de construction, et exécute les commandes de construction du dépôt.

## Fenêtre du dimanche

Heures de Paris
([../systeme/mises-a-jour.md](../systeme/mises-a-jour.md#calendrier-des-tâches-planifiées)) :

| Heure | Événement |
| --- | --- |
| 04:30 | le rôle `nvm` arrête `<application>.service` (déclaré dans `vars.nvm.services`) et met Node.js à jour ; Caddy sert sa page de maintenance |
| 05:00 | mise à jour complète de l'OS, puis redémarrage |
| démarrage | le service repart sur la version en place, et le déploiement construit puis bascule sur la dernière version de la branche |
| 06:00 | filet de sécurité du rôle `nvm` : si la machine n'a pas redémarré, `systemctl start <application>.service` |

L'application est donc reconstruite chaque semaine, sur un OS et un Node.js
à jour.

## Appliquer et vérifier

```bash
scripts/tofu-spoke apply                                 # après une modification de vars.runner
scripts/ansible-spoke site --diff --tags runner
```

Sur la machine : les commandes de [suivi](#suivre-un-déploiement), et
`sudo aa-status | grep <application>`.

## Limites

- **Mémoire pendant la construction.** La construction tourne à côté du
  service, qui reste en marche ; sur une petite gamme, elle s'appuie sur
  l'espace d'échange ([../systeme/swap.md](../systeme/swap.md)) et peut être
  lente. Elle est lancée avec `Nice=10` par l'unité.
- **Place disque.** Chaque version garde son arbre de travail, ses
  dépendances et sa construction : compter la taille d'une version fois
  `runner_releases_keep`, plus le dépôt et les caches, sur la partition
  racine.
- **Pas de sauvegarde des données** : `/var/lib/<application>` n'est
  sauvegardé par rien, comme le reste du disque.
- **Première mise en service** : le rôle ne construit rien. Après le premier
  passage d'Ansible, lancer `sudo systemctl start <application>-deploy` ;
  sans cela, rien ne tourne avant le prochain démarrage de l'OS.
- **Création du premier projet et du compte propriétaire** de l'application :
  laissées à l'exploitant de l'application, hors de ce dépôt.
- **Réseau** : la forge, le registre npm et ce que téléchargent les
  commandes de construction doivent être joignables en IPv6, ou leurs
  domaines listés dans `network_nat64_domains`
  ([../reseau/nat64.md](../reseau/nat64.md)).
- **Aucune alerte** : un déploiement en échec ne se voit que dans le journal
  ou par `systemctl --failed`.
- Le code construit est celui de la forge : le dépôt de l'application, et
  les dépendances qu'il déclare, sont de confiance pour la machine.
