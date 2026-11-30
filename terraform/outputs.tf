output "project" {
  description = "Projet Scaleway : identifiant et nom."
  value = {
    id   = scaleway_account_project.this.id
    name = scaleway_account_project.this.name
  }
}

output "instances" {
  description = "Instances par rôle : identifiant, nom, zone, adresses publiques."
  value = {
    for role, server in scaleway_instance_server.this : role => {
      id         = server.id
      name       = server.name
      zone       = server.zone
      public_ips = [for ip in server.public_ips : ip.address]
    }
  }
}

# Bootstrap OpenTofu -> Ansible : inventaire au format JSON d'Ansible.
#   scripts/tofu-spoke output -json ansible_inventory > ansible/inventory.json
output "ansible_inventory" {
  description = "Inventaire Ansible (JSON) des instances créées."
  value = {
    all = {
      vars = {
        ansible_user = var.admin_user.name
        domains      = var.domains
      }
      hosts = {
        for role, server in scaleway_instance_server.this : server.name => {
          ansible_host = try(server.public_ips[0].address, null)
          role         = role
          zone         = server.zone
        }
      }
    }
  }
}
