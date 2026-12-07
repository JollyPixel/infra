# Caddy : reverse proxy HTTPS

Caddy publie les sites de l'instance en HTTPS. Il obtient et renouvelle
lui-même ses certificats Let's Encrypt (client ACME intégré), sans agent
séparé. Quand un site n'a pas de service derrière lui, ou que ce service est
arrêté, injoignable ou figé, Caddy sert une page de maintenance.

## Données

`vars.caddy.sites` de l'instance, lu sous `services.caddy.sites`
(`caddy_sites`) : un site par entrée.

| Clé | Rôle |
| --- | --- |
| `address_role` | adresse dédiée du site : son nom DNS devient le nom du site, son adresse l'adresse d'écoute |
| `upstream` | service vers lequel relayer (`hôte:port`, par exemple `127.0.0.1:3000`) ; absent ou vide : page de maintenance seule |
| `stream_close_delay` | facultatif, durée Caddy (par exemple `5m`) : quand Caddy recharge sa configuration, les connexions longues (WebSocket) vers l'upstream restent ouvertes pendant ce délai au lieu d'être coupées aussitôt. Sans effet sans `upstream` |
| `response_timeout` | facultatif, durée Caddy : délai de réponse propre au site, à la place de `caddy_upstream_response_timeout` ([plus bas](#délais-de-lupstream)) ; chaîne vide : pas de limite pour ce site. Sans effet sans `upstream` |
| `gate` | facultatif, `true` : page de garde pour les navigateurs sans session ([plus bas](#page-de-garde)). Sans effet sans `upstream` |
| `gate_upstream` | facultatif, `hôte:port` du portail de connexion (service `gate`, par exemple `127.0.0.1:3100`) : avec `gate: true`, les navigateurs sans session sont renvoyés vers le portail au lieu de la page de garde statique ([plus bas](#portail-de-connexion)) |

Le port 443 doit être ouvert par une règle `inbound_rules` TCP 443 avec le
même `address_role`.

## Variables

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `caddy_sites` | `services.caddy.sites`, sinon vide | sites |
| `caddy_repository_url` | dépôt `stable` de l'éditeur | source APT de Caddy |
| `caddy_repository_key_url` | clé du même dépôt | clé de signature |
| `caddy_repository_keyring` | `/etc/apt/keyrings/caddy-stable.asc` | emplacement de la clé |
| `caddy_minimum_version` | `2.7` | plancher de version exigé par la configuration (`stream_close_delay`) |
| `caddy_maintenance_dir` | `/etc/caddy/maintenance` | dossier de la page de maintenance |
| `caddy_maintenance_retry_after` | `3600` | valeur de l'en-tête `Retry-After` (secondes) |
| `caddy_legal_source_dir` | `legal/build` du dépôt | dossier du poste où `scripts/legal-pdf` dépose les documents légaux |
| `caddy_legal_dir` | `/etc/caddy/maintenance/legal` | dossier des documents légaux sur la machine |
| `caddy_legal_documents` | `cgu.pdf`, `rgpd.pdf` | documents légaux servis sous `/legal/` |
| `caddy_upstream_dial_timeout` | `3s` | délai maximal d'établissement de la connexion vers l'upstream (`dial_timeout`) |
| `caddy_upstream_response_timeout` | `60s` | délai maximal d'attente du début de la réponse de l'upstream (`response_header_timeout`) ; vide : pas de limite |
| `caddy_gate_session_cookie` | `jolly_session_` | préfixe du nom du cookie de session du studio |
| `caddy_gate_pass_cookie` | `jolly_gate` | cookie de passage posé par « compte JollyPixel » |
| `caddy_gate_pass_max_age` | `900` | durée de vie du cookie de passage (secondes) |
| `caddy_gate_public_paths` | `^/p/[^/]+/(view\|play)/` | chemins jamais remplacés par la page de garde (expression régulière) : liens de partage et pages Play |

## HTTPS seulement

HTTP n'est pas exposé : Caddy obtient ses certificats par le port 443 (défi
TLS-ALPN-01). Pas de port 80, pas de redirection HTTP vers HTTPS. Dans le
`Caddyfile` :

- `auto_https disable_redirects` en options globales ;
- `tls { issuer acme { disable_http_challenge } }` pour chaque site ;
- `bind <adresse dédiée>` : Caddy n'écoute que sur l'adresse du site ;
- en-têtes `Strict-Transport-Security "max-age=31536000"`,
  `X-Content-Type-Options "nosniff"`, et retrait de `Server`.

Le certificat est demandé à Let's Encrypt au premier démarrage et renouvelé
par Caddy.

## Ce que fait le rôle

1. pose la clé et la source du **dépôt officiel de l'éditeur**
   (`/etc/apt/keyrings/caddy-stable.asc`,
   `/etc/apt/sources.list.d/caddy-stable.list`, signée par cette clé) : la
   distribution livre une version trop ancienne ;
2. installe le paquet `caddy`. La version n'est pas fixée : elle suit les
   mises à jour de l'OS (mise à jour complète du dimanche,
   [../systeme/mises-a-jour.md](../systeme/mises-a-jour.md)). Seul un Caddy
   plus ancien que `caddy_minimum_version` (ou dont la version ne se lit pas)
   est mis à niveau par le rôle ;
3. pose la page de maintenance dans `/etc/caddy/maintenance/index.html`,
   la page d'erreur générique dans `/etc/caddy/maintenance/error.html` et la
   page de garde dans `/etc/caddy/maintenance/gate.html`, et l'icône des
   sites dans `/etc/caddy/maintenance/favicon.svg`
   (dossier `0750`, fichiers `0640`, groupe `caddy`) ; la seconde est copiée
   telle quelle, comme la page de garde, leurs accolades étant un gabarit de
   Caddy ;
4. pose son profil AppArmor (`templates/apparmor.j2`) par `apparmor` /
   `tasks_from: profile`, avant toute mise en service
   ([../systeme/apparmor.md](../systeme/apparmor.md)) ;
5. écrit `/etc/caddy/Caddyfile` (droits 640, groupe `caddy`), contrôlé par
   `caddy validate` avant d'être posé ; Caddy est rechargé en cas de
   changement ;
6. pose un complément de l'unité,
   `/etc/systemd/system/caddy.service.d/override.conf` : relance après un
   échec, démarrage de l'OS compris ;
7. active et démarre `caddy.service`.

### Page de maintenance

La page est **un seul fichier HTML autonome**,
`ansible/roles/caddy/files/maintenance.html` : styles dans le fichier, logo
intégré en base64 (`data:image/png;base64,…`), aucune police, aucun script,
aucune requête externe. Elle s'affiche donc même quand rien d'autre ne
répond.

Elle est servie avec le code **503** quand le site n'a pas d'`upstream`
(toute requête reçoit la page), ou quand son `upstream` fait défaut. Trois
cas mènent alors à la page :

| Cas | Ce que voit Caddy | Délai avant la page |
| --- | --- | --- |
| **arrêté** | connexion refusée : rien n'écoute sur le port | immédiat |
| **injoignable** | la connexion ne s'établit pas | au plus `caddy_upstream_dial_timeout` (3 s) |
| **figé** | la connexion s'établit, mais aucun début de réponse n'arrive | `caddy_upstream_response_timeout` (60 s), ou `response_timeout` du site |

Dans les trois cas, Caddy produit lui-même une erreur 502 ou 504 ; le bloc
`handle_errors` du site intercepte les erreurs 502, 503 et 504 de Caddy et
sert la page à leur place.

**Une erreur renvoyée par l'application elle-même est transmise telle
quelle**, par choix : une réponse 500 ou 503 de l'application est une
réponse, avec son propre contenu (message d'erreur d'une API, page de
l'application), que Caddy n'a pas à masquer. Seules les défaillances que
Caddy constate en joignant l'upstream mènent à la page de maintenance.

#### Page d'erreur générique

Toute **autre** erreur que Caddy produit lui-même sur un site qui a un
`upstream` (hors 502, 503 et 504) reçoit une page d'erreur générique,
`ansible/roles/caddy/files/error.html`, au lieu de la réponse brute de
Caddy. Comme la page de maintenance, c'est un fichier HTML autonome (styles
et logo intégrés, aucune requête externe), servi avec les mêmes en-têtes,
sauf `Retry-After`. Elle est rendue par la directive `templates` : Caddy y
insère le code et le libellé de l'erreur, et choisit le message selon que le
code commence par 4 (erreur de la requête) ou non. **Le code HTTP de
l'erreur est conservé.** Les erreurs renvoyées par l'application ne passent
pas par cette page non plus, à une exception près.

**Page inconnue de l'application (404).** Quand le navigateur demande une
page (`GET` avec `Sec-Fetch-Dest: document`) et que l'application répond 404,
par exemple pour un projet qui n'existe pas, Caddy sert la page d'erreur
générique avec le code 404 au lieu du « Not Found » brut de l'application.
Les autres requêtes (API, ressources, WebSocket) gardent la réponse de
l'application, dont le contenu JSON est lu par le studio.

#### Délais de l'upstream

Le délai de réponse ne porte que sur **l'attente des premiers octets de la
réponse** (ses en-têtes). Il ne limite pas :

- la durée d'un envoi (téléversement) ni d'un téléchargement : une fois la
  réponse commencée, le transfert dure le temps qu'il faut ;
- une connexion WebSocket établie, qui reste ouverte aussi longtemps que
  l'application et le client la gardent.

Une requête légitime dont l'application met plus de 60 secondes à commencer
la réponse (traitement long avant le premier octet) reçoit en revanche la
page de maintenance : donner à ce site un `response_timeout` plus long, ou
une chaîne vide pour lever la limite.

Toute requête, quel que soit son chemin, reçoit le même fichier (`rewrite`
vers `/index.html`), avec ces en-têtes :

| En-tête | Valeur |
| --- | --- |
| `Retry-After` | `caddy_maintenance_retry_after` (3600 s) |
| `Cache-Control` | `no-store` : la page n'est jamais gardée en cache, le site revient dès que l'upstream répond |
| `Content-Security-Policy` | `default-src 'none'; style-src 'unsafe-inline'; img-src 'self' data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'` |
| `Server` | retiré |

La politique de sécurité de contenu n'autorise que les styles intégrés, les
images en `data:` et les images du site lui-même (`'self'`, pour l'icône
`/favicon.svg`, servie par Caddy) : toute ressource externe ajoutée à la page
serait bloquée par le navigateur.

**Fenêtre du dimanche.** Le dimanche à 04:30 (heure de Paris), la mise à jour
de Node.js arrête les services Node.js déclarés et ne les relance pas
([nodejs.md](nodejs.md#mise-à-jour-planifiée)) ; ils repartent au redémarrage
qui suit la mise à jour de l'OS, à 05:00. Entre les deux, les sites dont
l'upstream est un de ces services affichent la page de maintenance. Pendant
le redémarrage lui-même, Caddy est arrêté : aucune page ne répond. Après
le démarrage, le déploiement de l'application redémarre son service quand
une nouvelle version est construite : la page s'affiche le temps de ce
redémarrage ([runner.md](runner.md#fenêtre-du-dimanche)).

#### Modifier la page

1. éditer `ansible/roles/caddy/files/maintenance.html`, en gardant un fichier
   autonome : styles dans la balise `<style>`, images en `data:` (par exemple
   `base64 -w0 logo.png` pour produire la chaîne), aucun lien vers une
   ressource externe ;
2. l'ouvrir dans un navigateur depuis le poste pour la relire ;
3. l'appliquer : `scripts/ansible-spoke site --diff --tags caddy`. Le fichier
   est relu par Caddy à chaque requête : pas de rechargement nécessaire.

#### Tester la page

Sur un site sans `upstream`, depuis le poste :

```bash
curl -6 -si https://<nom DNS du site> | head -20    # 503, Retry-After, Cache-Control, Content-Security-Policy
```

Sur un site avec `upstream`, arrêter le service le temps du test, puis le
relancer :

```bash
sudo systemctl stop <service>     # sur la machine
curl -6 -si https://<nom DNS du site> | head -20    # depuis le poste : la page, en 503
sudo systemctl start <service>    # sur la machine
```

Dans un navigateur, la console de développement ne doit signaler aucune
ressource bloquée par la politique de sécurité de contenu.

### Page de garde

Sur un site avec `gate: true` sans `gate_upstream`, une **page** demandée par un navigateur sans
session est remplacée par la page de garde,
`ansible/roles/caddy/files/gate.html` (posée dans
`/etc/caddy/maintenance/gate.html`). C'est un fichier autonome à la charte
de la page de maintenance, rendu par la directive `templates` : Caddy y
insère l'adresse demandée, pour y revenir après la connexion. La page est
servie à l'adresse demandée (pas de redirection), avec le code 200 et les
mêmes en-têtes que la page d'erreur.

Elle propose les modes de connexion. Steam, GitHub et Google sont affichés
comme « bientôt disponibles » (étape suivante : un portail d'identité). Le
lien « compte JollyPixel » mène à `/_gate/local` : Caddy pose un cookie de
passage (`jolly_gate`, 15 minutes, `HttpOnly`, `Secure`, `SameSite=Lax`) et
renvoie à la page demandée, où le studio affiche sa propre connexion. Seul un
chemin local est accepté comme retour (commençant par `/`, sans `//` ni
`/\`) ; toute autre valeur ramène à l'accueil.

| Population | Ce que voit Caddy | Résultat |
| --- | --- | --- |
| session active | cookie dont le nom commence par `caddy_gate_session_cookie` | studio |
| connexion locale en cours | cookie de passage | studio (sa propre connexion) |
| agents IA (golem, MCP), invités par lien | API, WebSocket : pas une page (`Sec-Fetch-Dest` autre que `document`, ou absent) | studio, qui vérifie le jeton |
| liens de partage, pages Play | chemin de `caddy_gate_public_paths` | studio |
| cadres des éditeurs, fichiers, API | pas une page | studio |
| première visite, session expirée | page demandée (`GET`, `Sec-Fetch-Dest: document`) sans cookie | page de garde |

**C'est un aiguillage, pas une protection** : Caddy ne regarde que la
présence des cookies, pas leur validité. Le studio vérifie toujours lui-même
chaque session et chaque jeton. Un cookie de session expiré mène au studio,
qui affiche sa connexion ; un navigateur sans en-têtes `Sec-Fetch-*` (très
ancien) passe aussi directement.

Pour tester depuis le poste :

```bash
curl -6 -s -H 'Sec-Fetch-Dest: document' https://<nom DNS du site>/projects/ | grep '<title>'   # page de garde
curl -6 -s -o /dev/null -w '%{http_code}\n' https://<nom DNS du site>/api/accounts/me            # 401 du studio
curl -6 -si 'https://<nom DNS du site>/_gate/local?next=%2Fprojects%2F' | grep -i 'location\|set-cookie'
```

### Portail de connexion

Sur un site avec `gate: true` et `gate_upstream`, le portail de connexion
(service `gate` de l'application, posé par le rôle `runner` comme service
compagnon : [runner.md](runner.md#services-compagnons)) remplace la page de
garde statique :

- `/_gate/*` est relayé au portail : ses pages, `/_gate/local` (le cookie de
  passage `jolly_gate=local`, posé désormais par le portail) et les retours
  des fournisseurs (`/_gate/github/callback`, `/_gate/google/callback`) ;
- une page demandée sans cookie (mêmes règles que la page de garde, tableau
  ci-dessus) reçoit un **renvoi 302** vers `/_gate/?next=<adresse demandée>`.
  Le renvoi est un gabarit de Caddy, `ansible/roles/caddy/files/gate-redirect.html`
  (posé dans `/etc/caddy/maintenance/`) : il encode l'adresse complète, chemin
  et paramètres, pour qu'un lien d'invitation (`?invitation=<jeton>`) arrive
  intact au portail ;
- portail arrêté ou injoignable : page de maintenance, comme pour le studio.

Le portail joint le studio en direct (`127.0.0.1:3000`), par la route de
connexion de confiance. **Sur tous les sites relayés**, avec ou sans
portail, Caddy refuse cette route depuis l'extérieur (404, page d'erreur) :
`/api/accounts/trusted` et `/p/<projet>/api/accounts/trusted`, sous-chemins
compris. Caddy compare un chemin nettoyé (barres obliques fusionnées), sans
tenir compte de la casse, après décodage des `%xx`.

Pour tester depuis le poste :

```bash
curl -6 -si -H 'Sec-Fetch-Dest: document' 'https://<nom DNS du site>/p/<projet>/?invitation=x' | grep -i '^location'   # renvoi vers /_gate/?next=…
curl -6 -s -o /dev/null -w '%{http_code}\n' https://<nom DNS du site>/_gate/                                          # 200 du portail
curl -6 -s -o /dev/null -w '%{http_code}\n' -X POST https://<nom DNS du site>/api/accounts/trusted                   # 404 de Caddy
```

### Documents légaux

Tous les sites servent les conditions générales d'utilisation
(`/legal/cgu.pdf`) et la politique de confidentialité (`/legal/rgpd.pdf`),
avant toute autre règle : en maintenance comme derrière la page de garde.
Les pages de maintenance et de garde y renvoient par leur pied de page ; le
portail d'identité y renvoie aussi (`JOLLY_GATE_TERMS_URL`,
`JOLLY_GATE_PRIVACY_URL`), et l'écran de consentement OAuth de Google les
demande.

Caddy sert des PDF : rien à intégrer au site, un seul fichier à remplacer.
Le script produit aussi chaque document en page HTML autonome (style intégré,
adaptée aux écrans) : Google refuse une politique de confidentialité en PDF
et la veut en HTML sur le domaine de la page d'accueil, où le site de
documentation publie donc `rgpd.html`. Ces documents portent l'identité de l'éditeur, du directeur de la
publication, du responsable de l'hébergement et les moyens de contact : ces
valeurs restent sur le poste, comme l'inventaire.

| Fichier | Versionné | Rôle |
| --- | --- | --- |
| `legal/cgu.html`, `legal/rgpd.html` | oui | modèles des documents, avec des `${clé}` à remplir |
| `legal/style.css` | oui | mise en page A4 à l'impression, adaptée aux écrans, commune aux deux |
| `legal/identity.json.example` | oui | liste des clés à remplir |
| `legal/identity.json` | **non** | valeurs réelles (droits 600) |
| `legal/build/*.pdf`, `legal/build/*.html` | **non** | documents produits ; le rôle copie les PDF |

```bash
cp legal/identity.json.example legal/identity.json && chmod 600 legal/identity.json
# le remplir, puis :
scripts/legal-pdf
scripts/ansible-spoke site --diff --tags caddy
```

`scripts/legal-pdf` refuse une valeur vide ou laissée à `<…>` (sauf
`contact_phone` et `host_certification`, omis s'ils sont vides), puis imprime
les deux modèles remplis dans `legal/build/`, en HTML et, avec un navigateur
Chromium sans interface, en PDF :
`LEGAL_PDF_BROWSER` s'il est défini, sinon `chromium`, `google-chrome` ou
`microsoft-edge` du `PATH`, sinon, sous WSL, Chrome ou Edge de Windows. Le
rôle s'arrête si un PDF manque sur le poste.

Une modification de fond (nouveau traitement de données, nouveau cookie,
nouveau fournisseur de connexion) passe par les modèles ; la date
`effective_date` change avec chaque nouvelle version.

### Icône des sites

Tous les sites servent l'icône JollyPixel sous `/favicon.svg`, avant toute
autre règle, comme les documents légaux : en maintenance comme derrière la
page de garde. C'est l'icône du site de documentation (`docs/favicon.svg` du
dépôt de l'éditeur), copiée dans `ansible/roles/caddy/files/favicon.svg` :
un fichier public, pas une valeur de l'inventaire.

Les pages de maintenance, d'erreur et de garde la déclarent
(`<link rel="icon" type="image/svg+xml" href="/favicon.svg">`). Les
navigateurs demandent aussi `/favicon.ico` d'office, pour une page qui ne
déclare pas d'icône : Caddy y répond par le même fichier, avec le type
`image/svg+xml`, sans redirection. Les deux adresses sont servies avec
`Cache-Control "public, max-age=86400"`.

Pour changer l'icône, remplacer le fichier dans le rôle (en reprenant celui
de l'éditeur), puis `scripts/ansible-spoke site --diff --tags caddy`. Pour
tester depuis le poste :

```bash
curl -6 -sI https://<nom DNS du site>/favicon.svg    # 200, image/svg+xml
curl -6 -sI https://<nom DNS du site>/favicon.ico    # 200, image/svg+xml
```

### Relance après un échec

Caddy écoute sur une adresse IPv6 dédiée. Au démarrage de l'OS, une adresse
reste un instant « en vérification » (détection de doublon) : une écoute
tentée à ce moment échoue. Le service est donc relancé jusqu'à ce qu'elle
réussisse, et après toute défaillance : `Restart=on-failure`,
`RestartSec=5s`, et `StartLimitIntervalSec=0` (pas de limite au nombre de
relances).

### Profil AppArmor

Le profil `caddy` (`/usr/bin/caddy`) porte `attach_disconnected`, sans quoi
le service ne démarre pas, même en apprentissage. Il autorise l'écoute sur
les ports privilégiés, le réseau IPv4 et IPv6, la lecture de `/etc/caddy`
(page de maintenance comprise) et des tables de types MIME
(`/usr/share/mime/globs2`, `/etc/mime.types`) ; l'icône est sous
`/etc/caddy`, déjà lisible, l'écriture dans
`/var/lib/caddy`, `/var/log/caddy` et `/run/caddy`, et le socket de
notification de systemd.

## Appliquer et vérifier

```bash
scripts/tofu-spoke apply
scripts/ansible-spoke site --diff --tags caddy
```

Sur la machine :

```bash
caddy version
systemctl status caddy
journalctl -u caddy --since today        # obtention des certificats
sudo aa-status | grep caddy
apt-cache policy caddy                   # origine : dépôt de l'éditeur
```

Depuis le poste : `curl -6 -sI https://<nom DNS du site>`.

## Pièges

- `address_role` doit désigner une adresse qui porte un nom DNS : sans nom,
  pas de certificat.
- Le défi TLS-ALPN-01 exige que Let's Encrypt joigne le port 443 de l'adresse
  du site : la règle `inbound_rules` du port 443 doit l'autoriser
  (`sources` par défaut `::/0`).
- Un upstream figé n'est détecté qu'au bout du délai de réponse : chaque
  visiteur attend jusqu'à 60 secondes avant de voir la page de maintenance.
- Ajouter un site à une instance neuve ne fonctionne qu'après le passage du
  rôle `network`, qui pose l'adresse dédiée.
- Le dépôt de l'éditeur doit être joignable en IPv6 depuis la machine, ou
  son domaine ajouté à `network_nat64_domains`
  ([../reseau/nat64.md](../reseau/nat64.md)).
- Une nouvelle version de Caddy arrive avec la mise à jour complète du
  dimanche, pas avec les mises à jour de sécurité quotidiennes, qui ne
  portent que sur les origines de sécurité de la distribution.
