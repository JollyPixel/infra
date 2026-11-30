output "project" {
  description = "Projet Scaleway : identifiant et nom."
  value = {
    id   = scaleway_account_project.this.id
    name = scaleway_account_project.this.name
  }
}

# Lu par scripts/kp-project-key, qui range ces valeurs dans KeePass sans les
# afficher. Ne jamais lancer `output project_credentials` à la main.
output "project_credentials" {
  description = "Clé API du projet (application IAM limitée au projet)."
  sensitive   = true
  value = {
    access_key = scaleway_iam_api_key.project.access_key
    secret_key = scaleway_iam_api_key.project.secret_key
    project_id = scaleway_account_project.this.id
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

# Lignes de fichier hosts : les administrateurs désignent une machine par son
# nom du domaine externe plutôt que par son adresse IPv6.
output "hosts" {
  description = "Lignes « adresse nom » à ajouter au fichier hosts des administrateurs."
  value = [
    for server in scaleway_instance_server.this : "${server.public_ips[0].address} ${server.name}.${var.domains.extranet} ${server.name}"
    if length(server.public_ips) > 0
  ]
}
