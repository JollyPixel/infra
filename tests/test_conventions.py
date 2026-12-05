"""Conventions du dépôt, vérifiées plutôt qu'écrites.

    python3 -m unittest discover -s tests

Chaque test remplace une règle qui était en prose dans AGENTS.md. Aucun test
ne lit l'inventaire confidentiel : voir scripts/check-leaks pour cela.
"""

import importlib.machinery
import importlib.util
import json
import re
import subprocess
import unittest
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
ROLES = ROOT / "ansible" / "roles"
TASK_MODULES_WRITING_FILES = ("ansible.builtin.template", "ansible.builtin.copy")


def tracked_files():
    out = subprocess.run(
        ["git", "ls-files", "-z"], cwd=ROOT, capture_output=True, check=True
    ).stdout.decode()
    return [ROOT / p for p in out.split("\0") if p and (ROOT / p).is_file()]


def load_check_leaks():
    loader = importlib.machinery.SourceFileLoader("check_leaks", str(ROOT / "scripts" / "check-leaks"))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader("check_leaks", loader))
    loader.exec_module(module)
    return module


def role_names():
    return sorted(p.name for p in ROLES.iterdir() if p.is_dir())


def role_tasks(role):
    """(fichier, tâche) de chaque tâche d'un rôle, blocs compris."""

    def walk(tasks, path):
        for task in tasks or []:
            yield path, task
            for key in ("block", "rescue", "always"):
                yield from walk(task.get(key), path)

    for path in sorted((ROLES / role / "tasks").glob("*.yml")):
        yield from walk(yaml.safe_load(path.read_text()), path)


class AgentInstructions(unittest.TestCase):
    def test_agents_md_is_the_only_instruction_file(self):
        """Un seul fichier pour les agents : AGENTS.md."""
        for name in (
            "CLAUDE.md",
            "GEMINI.md",
            ".cursorrules",
            ".windsurfrules",
            ".github/copilot-instructions.md",
            ".cursor",
            ".clinerules",
        ):
            self.assertFalse(
                (ROOT / name).exists() or (ROOT / name).is_symlink(),
                f"{name} : seul AGENTS.md s'adresse aux agents",
            )


class AnsibleRoles(unittest.TestCase):
    def test_every_role_is_played_with_a_tag_of_its_name(self):
        site = yaml.safe_load((ROOT / "ansible" / "site.yml").read_text())[0]
        played = {}
        for entry in site["roles"]:
            played[entry["role"]] = entry.get("tags", [])
        pre = {
            t["ansible.builtin.import_role"]["name"]
            for t in site.get("pre_tasks", [])
            if "ansible.builtin.import_role" in t
        }
        for role in role_names():
            if role in pre:
                continue
            self.assertIn(role, played, f"rôle {role} absent de ansible/site.yml")
            self.assertEqual(played[role], [role], f"rôle {role} : tags: [{role}] attendu")

    def test_every_role_is_documented(self):
        index = (ROOT / "docs" / "README.md").read_text()
        for role in role_names():
            if role == "cloud_init_wait":
                continue
            self.assertIn(f"`{role}`", index, f"rôle {role} absent de docs/README.md")

    def test_apparmor_profiles_live_in_service_roles(self):
        """Le rôle apparmor ne connaît aucun service ; chaque service pose son profil."""
        apparmor_text = "\n".join(
            p.read_text() for p in (ROLES / "apparmor").rglob("*") if p.is_file()
        )
        for role in role_names():
            if role == "apparmor":
                continue
            self.assertNotRegex(
                apparmor_text, rf"\b{role}\b", f"le rôle apparmor nomme le rôle {role}"
            )
            if (ROLES / role / "templates" / "apparmor.j2").exists():
                uses_profile = any(
                    t.get("ansible.builtin.include_role", {}).get("name") == "apparmor"
                    and t["ansible.builtin.include_role"].get("tasks_from") == "profile"
                    for _, t in role_tasks(role)
                )
                self.assertTrue(
                    uses_profile,
                    f"{role} : templates/apparmor.j2 se pose par include_role apparmor, tasks_from: profile",
                )
        self.assertFalse(
            (ROLES / "apparmor" / "templates").exists(),
            "les modèles de profil vivent dans les rôles de service",
        )

    # Fichiers pour lesquels un contrôleur existe : la tâche doit le passer en validate.
    VALIDATED = [
        (re.compile(r"sshd_config|sshd_config_file"), "sshd -t"),
        (re.compile(r"Caddyfile"), "caddy validate"),
        (re.compile(r"nftables"), "nft --check"),
        (re.compile(r"apparmor\.d"), "apparmor_parser"),
        (re.compile(r"logrotate\.(conf|d)"), "logrotate"),
        (re.compile(r"sudoers"), "visudo"),
    ]

    def test_files_with_a_checker_are_validated_before_being_written(self):
        for role in role_names():
            for path, task in role_tasks(role):
                for module in TASK_MODULES_WRITING_FILES:
                    args = task.get(module)
                    if not isinstance(args, dict):
                        continue
                    where = f"{path.relative_to(ROOT)} : « {task.get('name')} »"
                    dest, src = str(args.get("dest", "")), str(args.get("src", ""))
                    if src.endswith(".sh.j2") or dest.endswith(".sh"):
                        self.assertIn("validate", args, f"{where} : validate: bash -n %s")
                    for pattern, checker in self.VALIDATED:
                        if pattern.search(dest):
                            self.assertIn(checker, str(args.get("validate", "")), f"{where} : validate: {checker} …")

    # Dossiers de compléments livrés par l'OS ; les autres (*.service.d,
    # journald.conf.d…) n'existent pas sur une machine neuve.
    DISTRO_DIRS = {
        "/etc/sysctl.d", "/etc/modprobe.d", "/etc/security/limits.d", "/etc/logrotate.d",
        "/etc/apt/apt.conf.d", "/etc/apt/preferences.d", "/etc/apt/sources.list.d",
        "/etc/profile.d", "/etc/audit/rules.d", "/etc/apparmor.d", "/etc/sudoers.d",
        "/etc/ssh/sshd_config.d", "/etc/cron.d",
    }

    def test_drop_in_directories_are_created_before_use(self):
        """Un premier déploiement ne doit pas échouer sur un dossier .d absent."""
        for role in role_names():
            tasks = list(role_tasks(role))
            created = " ".join(
                json.dumps(t, default=str)
                for _, t in tasks
                if "directory" in str((t.get("ansible.builtin.file") or {}).get("state", ""))
            )
            for path, task in tasks:
                for module in TASK_MODULES_WRITING_FILES:
                    args = task.get(module)
                    if not isinstance(args, dict):
                        continue
                    parent = str(Path(str(args.get("dest", ""))).parent)
                    if parent.endswith(".d") and parent not in self.DISTRO_DIRS:
                        self.assertIn(
                            parent, created,
                            f"{path.relative_to(ROOT)} : « {task.get('name')} » écrit dans {parent}, "
                            "que le rôle ne crée pas (ansible.builtin.file, state: directory)",
                        )

    ENV_LOOKUP = re.compile(r"lookup\(\s*['\"](ansible\.builtin\.)?env['\"]")
    SECRET_SOURCE = re.compile(r"lookup\(\s*['\"](ansible\.builtin\.)?env['\"]|getent\s+shadow|\"database\": \"g?shadow\"")
    SECRET_NAME = re.compile(r"password|secret|token|passphrase", re.I)

    def secret_markers(self, role):
        """Motifs qui trahissent un secret : lecture de l'environnement du poste,
        variables par défaut qui en viennent, noms de variables explicites."""
        names = set()
        defaults = ROLES / role / "defaults" / "main.yml"
        values = (yaml.safe_load(defaults.read_text()) if defaults.exists() else None) or {}
        for name, value in values.items():
            if self.ENV_LOOKUP.search(str(value)) or self.SECRET_NAME.search(name):
                names.add(name)
        return names

    def test_tasks_handling_secrets_are_no_log(self):
        for role in role_names():
            names = self.secret_markers(role)
            for path, task in role_tasks(role):
                if "ansible.builtin.assert" in task:
                    continue  # l'expression est évaluée, jamais affichée
                body = {k: v for k, v in task.items() if k not in ("name", "block", "rescue", "always")}
                text = json.dumps(body, default=str)
                for module in TASK_MODULES_WRITING_FILES:
                    args = task.get(module)
                    src = args.get("src") if isinstance(args, dict) else None
                    if src and (ROLES / role / "templates" / src).is_file():
                        text += (ROLES / role / "templates" / src).read_text()
                expressions = re.findall(r"\{\{(.*?)\}\}|\{%(.*?)%\}", text, re.S)
                used = set(re.findall(r"[A-Za-z_]\w*", " ".join(a + b for a, b in expressions)))
                handles_secret = bool(self.SECRET_SOURCE.search(text)) or bool(used & names) or any(
                    self.SECRET_NAME.search(v) for v in used
                )
                if handles_secret and task.get("register"):
                    names.add(task["register"])  # le résultat d'une tâche secrète l'est aussi
                if handles_secret:
                    self.assertTrue(
                        task.get("no_log") is True,
                        f"{path.relative_to(ROOT)} : « {task.get('name')} » manipule un secret sans no_log: true",
                    )


class Inventory(unittest.TestCase):
    # Variables fournies par scripts/tofu-spoke, jamais par l'inventaire.
    FROM_WRAPPER = {
        "scaleway_project_credentials",
        "scaleway_organization_credentials",
        "admin_password_hash",
    }

    def test_example_declares_every_inventory_variable(self):
        text = "\n".join(p.read_text() for p in (ROOT / "terraform").glob("*.tf"))
        declared = set(re.findall(r'^variable "([^"]+)"', text, re.M))
        example = json.loads((ROOT / "configuration.tfvars.json.example").read_text())
        self.assertEqual(
            set(example), declared - self.FROM_WRAPPER,
            "configuration.tfvars.json.example et terraform/variables.tf divergent",
        )


class Documentation(unittest.TestCase):
    LINK = re.compile(r"\]\(([^)\s]+)\)")

    @staticmethod
    def anchors(md):
        found = set()
        for heading in re.findall(r"^#+\s+(.*)$", md, re.M):
            slug = re.sub(r"[^\w\- ]", "", heading.strip().lower()).replace(" ", "-")
            found.add(slug)
        return found

    def test_relative_links_resolve(self):
        for path in tracked_files():
            if path.suffix != ".md":
                continue
            for target in self.LINK.findall(path.read_text()):
                if re.match(r"[a-z]+:", target) or target.startswith("#"):
                    continue
                file, _, anchor = target.partition("#")
                dest = (path.parent / file).resolve()
                where = f"{path.relative_to(ROOT)} → {target}"
                self.assertTrue(dest.exists(), f"lien mort : {where}")
                if anchor and dest.suffix == ".md":
                    self.assertIn(anchor, self.anchors(dest.read_text()), f"ancre morte : {where}")


class Attribution(unittest.TestCase):
    # Le motif est celui du hook commit-msg (scripts/check-leaks).
    PATTERN = load_check_leaks().ATTRIBUTION

    def test_no_ai_attribution_in_tracked_files(self):
        for path in tracked_files():
            try:
                text = path.read_text()
            except UnicodeDecodeError:
                continue
            match = self.PATTERN.search(text)
            self.assertIsNone(match, f"{path.relative_to(ROOT)} : mention d'outil d'IA")


if __name__ == "__main__":
    unittest.main()
