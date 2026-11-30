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

output "public_ips" {
  description = "IP flexibles par rôle : identifiant, type, bloc, adresses dédiées et leurs enregistrements DNS."
  value = {
    for role, ip in local.ips : role => {
      id      = ip.id
      type    = ip.type
      zone    = ip.zone
      address = ip.address
      prefix  = ip.prefix
      addresses = {
        for address in values(local.addresses) : address.role => {
          address = address.address
          fqdn    = try(address.dns.fqdn, null)
          comment = address.comment
        } if address.ip_role == role
      }
    }
  }
}

# Bootstrap OpenTofu -> Ansible : inventaire au format JSON d'Ansible.
#   scripts/tofu-spoke output -json ansible_inventory > ansible/inventory.json
# Chaque hôte porte ce qu'Ansible doit configurer et qu'OpenTofu ne pose pas
# sur la machine : les adresses dédiées de ses blocs IPv6 (network_addresses)
# et les noms DNS qui les désignent.
output "ansible_inventory" {
  description = "Inventaire Ansible (JSON) des instances créées, avec leurs adresses dédiées et leurs noms DNS."
  value = {
    all = {
      vars = {
        ansible_user = var.admin_user.name
        domains      = var.domains
      }
      hosts = {
        for role, server in scaleway_instance_server.this : server.name => {
          # SSH public fermé (ssh_sources vide) et tunnel d'administration
          # déclaré : Ansible joint la machine par son adresse dans le tunnel.
          ansible_host = (
            length(local.instances[role].ssh_sources) == 0 && can(local.instances[role].vars.wireguard.network)
            ? replace(local.instances[role].vars.wireguard.network, "/::\\/[0-9]+$/", "::1")
            : try(server.public_ips[0].address, null)
          )
          role = role
          zone = server.zone
          # Blocs attachés à l'instance.
          public_ips = [
            for ip_role in local.instances[role].public_ip_roles : {
              role    = ip_role
              type    = local.ips[ip_role].type
              address = local.ips[ip_role].address
              prefix  = local.ips[ip_role].prefix
            }
          ]
          # Adresses dédiées à ajouter à l'interface publique.
          network_addresses = [
            for address in values(local.addresses) : {
              role          = address.role
              ip_role       = address.ip_role
              address       = address.address
              prefix_length = address.prefix_length
              cidr          = "${address.address}/${address.prefix_length}"
              fqdn          = try(address.dns.fqdn, null)
              comment       = address.comment
            } if contains(local.instances[role].public_ip_roles, address.ip_role)
          ]
          # Pare-feu de l'OS : mêmes règles que le security group, avec en plus
          # l'adresse de destination quand un port est réservé à une adresse dédiée.
          firewall_ssh_sources = local.instances[role].ssh_sources
          firewall_inbound_rules = [
            for rule in local.instances[role].inbound_rules : {
              protocol = rule.protocol
              port     = rule.port
              sources  = rule.sources
              comment  = rule.comment
              address = rule.address_role == null ? null : one([
                for address in values(local.addresses) : address.address
                if address.role == rule.address_role && contains(local.instances[role].public_ip_roles, address.ip_role)
              ])
            }
          ]
          # Services de l'instance (vars de l'inventaire, transmises telles quelles).
          services = local.instances[role].vars
          # Les mêmes, par rôle : network_address.PLAY.address, .fqdn...
          network_address = {
            for address in values(local.addresses) : address.role => {
              address = address.address
              cidr    = "${address.address}/${address.prefix_length}"
              fqdn    = try(address.dns.fqdn, null)
            } if contains(local.instances[role].public_ip_roles, address.ip_role)
          }
        }
      }
    }
  }
}

# Lignes de fichier hosts : les administrateurs désignent une machine par son
# nom du domaine externe. Le nom mène à l'adresse de la machine dans le tunnel
# d'administration quand elle en a un (vars.wireguard.network : la machine y
# prend la première adresse), sinon à son adresse publique.
output "hosts" {
  description = "Lignes « adresse nom » à ajouter au fichier hosts des administrateurs (adresse du tunnel si la machine en a un)."
  value = [
    for role, server in scaleway_instance_server.this : format(
      "%s %s.%s",
      try(
        replace(local.instances[role].vars.wireguard.network, "/::\\/[0-9]+$/", "::1"),
        server.public_ips[0].address,
      ),
      server.name,
      var.domains.extranet,
    )
    if length(server.public_ips) > 0 || can(local.instances[role].vars.wireguard.network)
  ]
}
