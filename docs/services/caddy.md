# Caddy : reverse proxy HTTPS

Caddy publie les sites de l'instance en HTTPS. Il obtient et renouvelle
lui-même ses certificats Let's Encrypt (client ACME intégré), sans agent
séparé.

## Données

`vars.caddy.sites` de l'instance, lu sous `services.caddy.sites`
(`caddy_sites`) : un site par entrée.

| Clé | Rôle |
| --- | --- |
| `address_role` | adresse dédiée du site : son nom DNS devient le nom du site, son adresse l'adresse d'écoute |
| `upstream` | service vers lequel relayer (`hôte:port`) ; vide : page d'attente en 503 (« Service en cours d'installation. ») |

Le port 443 doit être ouvert par une règle `inbound_rules` TCP 443 avec le
même `address_role`.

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

1. installe le paquet `caddy` ;
2. pose son profil AppArmor (`templates/apparmor.j2`) par `apparmor` /
   `tasks_from: profile`, avant toute mise en service
   ([../systeme/apparmor.md](../systeme/apparmor.md)) ;
3. écrit `/etc/caddy/Caddyfile` (droits 640, groupe `caddy`), contrôlé par
   `caddy validate` avant d'être posé ; Caddy est rechargé en cas de
   changement ;
4. pose un complément de l'unité,
   `/etc/systemd/system/caddy.service.d/override.conf` : relance après un
   échec, démarrage de l'OS compris ;
5. active et démarre `caddy.service`.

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
les ports privilégiés, le réseau IPv4 et IPv6, la lecture de `/etc/caddy`,
l'écriture dans `/var/lib/caddy`, `/var/log/caddy` et `/run/caddy`, et le
socket de notification de systemd.

## Appliquer et vérifier

```bash
scripts/tofu-spoke apply
scripts/ansible-spoke site --diff --tags caddy
```

Sur la machine :

```bash
systemctl status caddy
journalctl -u caddy --since today        # obtention des certificats
sudo aa-status | grep caddy
```

Depuis le poste : `curl -6 -sI https://<nom DNS du site>`.

## Pièges

- `address_role` doit désigner une adresse qui porte un nom DNS : sans nom,
  pas de certificat.
- Le défi TLS-ALPN-01 exige que Let's Encrypt joigne le port 443 de l'adresse
  du site : la règle `inbound_rules` du port 443 doit l'autoriser
  (`sources` par défaut `::/0`).
- Ajouter un site à une instance neuve ne fonctionne qu'après le passage du
  rôle `network`, qui pose l'adresse dédiée.
