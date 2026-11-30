# AppArmor

Le rôle `apparmor` pose le socle (AppArmor actif, outils d'analyse) et décide
du mode des profils de service. Il ne connaît aucun service : **le profil
AppArmor d'un service vit dans le rôle du service** (`templates/apparmor.j2`),
qui le pose par `apparmor` / `tasks_from: profile` avant de démarrer le
service.

## Rôle `apparmor`

**Ce qu'il fait** : installe `apparmor` et `apparmor-utils`, vérifie que
`apparmor_mode` vaut `complain` ou `enforce`, active le service `apparmor`.

| Variable | Défaut | Rôle |
| --- | --- | --- |
| `apparmor_mode` | `complain` | mode des profils posés par les rôles de service : `complain` (apprentissage : rien n'est bloqué, les écarts sont journalisés par auditd) ou `enforce` |

Les profils livrés par la distribution gardent leur mode.

## Poser le profil d'un service : `tasks_from: profile`

Appel depuis le rôle du service :

```yaml
- ansible.builtin.include_role:
    name: apparmor
    tasks_from: profile
  vars:
    apparmor_profile_name: <nom du profil>
    apparmor_profile_src: <chemin du modèle, dans le rôle appelant>
```

`tasks/profile.yml` écrit le modèle dans `/etc/apparmor.d/<nom du profil>`,
contrôlé par `apparmor_parser --skip-kernel-load --skip-cache` avant d'être
posé, puis le charge (`apparmor_parser --replace`) s'il a changé. Le modèle
écrit `flags=({{ apparmor_mode }},…)` : le mode est décidé par le rôle
`apparmor`, pour tous les services. Le rôle appelant passe un chemin
absolu (`{{ role_path }}/templates/apparmor.j2`), puisque le modèle est rendu
depuis le rôle `apparmor`.

### L'option `attach_disconnected`

Un service lancé par systemd tourne dans un espace de montage isolé. Sans
l'option `attach_disconnected` dans les `flags` du profil, l'accès au socket
de notification de systemd (`/run/systemd/notify`) est refusé **même en
apprentissage**, et le service ne démarre pas. Tout profil de service doit
la porter, comme celui de Caddy :

```text
profile caddy /usr/bin/caddy flags=({{ apparmor_mode }},attach_disconnected) {
```

## Profils posés aujourd'hui

| Profil | Rôle | Modèle |
| --- | --- | --- |
| `caddy` | `caddy` | `ansible/roles/caddy/templates/apparmor.j2` |
| `<application>` | `runner` | `ansible/roles/runner/templates/apparmor.j2` ; profil nommé, attaché par l'unité du service (`AppArmorProfile=`), sans chemin d'exécutable ([../services/runner.md](../services/runner.md#confinement-du-service)) |

## Sortir de l'apprentissage

AppArmor est en apprentissage pour les profils de service : rien n'est
bloqué. Passer à `enforce` se décide après lecture du journal d'audit.

```bash
sudo aa-status                    # profils et modes
sudo aa-logprof                   # propose les règles manquantes d'après le journal d'audit
```

Reporter les règles retenues dans le modèle du rôle du service
(`templates/apparmor.j2`), puis passer `apparmor_mode` à `enforce`. La
variable n'est portée par aucune donnée de l'inventaire : la changer revient
à modifier `ansible/roles/apparmor/defaults/main.yml`, ou à la passer par
`-e` le temps d'un essai.

**Appliquer** :

```bash
scripts/ansible-spoke site --diff --tags apparmor
scripts/ansible-spoke site --diff --tags caddy     # repose le profil de Caddy
scripts/ansible-spoke site --diff --tags runner    # repose le profil de l'application
```

## Pièges

- Le mode est global : passer à `enforce` concerne tous les profils de
  service à la fois.
- `aa-logprof` écrit dans `/etc/apparmor.d` sur la machine ; le passage
  suivant d'Ansible écrase ces modifications si elles n'ont pas été reportées
  dans le modèle du rôle.
