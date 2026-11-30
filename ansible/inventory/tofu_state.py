#!/usr/bin/env python3
"""Inventaire dynamique Ansible : lit la sortie `ansible_inventory` d'OpenTofu.

Le state est local (terraform/terraform.tfstate) : la lecture ne demande
aucune clé Scaleway. Rien n'est écrit sur le disque, l'inventaire n'existe
que le temps de l'exécution.

    ansible-inventory -i ansible/inventory --list
"""
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GROUP = "scaleway_instances"


def tofu_output():
    command = ["tofu", f"-chdir={os.path.join(ROOT, 'terraform')}", "output", "-json", "ansible_inventory"]
    result = subprocess.run(command, capture_output=True, text=True, check=False)
    if result.returncode != 0:
        sys.exit(f"tofu_state.py : sortie ansible_inventory illisible (apply fait ?)\n{result.stderr.strip()}")
    return json.loads(result.stdout)["all"]


def inventory():
    source = tofu_output()
    hosts = source.get("hosts", {})
    return {
        "_meta": {"hostvars": hosts},
        "all": {"children": [GROUP], "vars": source.get("vars", {})},
        GROUP: {"hosts": sorted(hosts)},
    }


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--host":
        print(json.dumps(inventory()["_meta"]["hostvars"].get(sys.argv[2], {})))
    else:
        print(json.dumps(inventory()))


if __name__ == "__main__":
    main()
