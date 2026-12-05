locals {
  zone = var.region.zones[0]

  project_name = coalesce(var.project.name, join("-", [var.client, var.environment, var.application]))

  # Tags Scaleway : liste « clé=valeur », identité en tête.
  tags = [
    for key, value in merge(
      {
        client      = var.client
        environment = var.environment
        application = var.application
        managed_by  = "terraform"
      },
      var.tags,
    ) : "${key}=${value}" if value != null && value != ""
  ]

  ssh_keys   = { for key in var.scaleway_iam_ssh_keys : key.role => key }
  public_ips = { for ip in var.scaleway_public_ips : ip.role => merge(ip, { zone = coalesce(ip.zone, local.zone) }) }

  # IP flexibles : créées ici (managed) ou reprises par leur id (external).
  # Une seule forme en sortie, quelle que soit la provenance.
  ips = {
    for role, ip in local.public_ips : role => {
      id      = ip.id == null ? scaleway_instance_ip.this[role].id : data.scaleway_instance_ip.external[role].id
      address = ip.id == null ? scaleway_instance_ip.this[role].address : data.scaleway_instance_ip.external[role].address
      prefix  = ip.id == null ? scaleway_instance_ip.this[role].prefix : data.scaleway_instance_ip.external[role].prefix
      type    = ip.type
      zone    = ip.zone
    }
  }

  # Adresses dédiées d'un bloc IPv6, par « <rôle de l'IP>/<rôle de l'adresse> ».
  addresses = merge({}, [
    for role, ip in local.public_ips : {
      for address in ip.addresses : "${role}/${address.role}" => {
        ip_role       = role
        role          = address.role
        comment       = address.comment
        address       = cidrhost(local.ips[role].prefix, address.host)
        prefix_length = tonumber(split("/", local.ips[role].prefix)[1])
        dns = address.dns == null ? null : {
          zone = coalesce(address.dns.zone, var.domains.internet)
          name = address.dns.name
          ttl  = address.dns.ttl
          fqdn = "${address.dns.name}.${coalesce(address.dns.zone, var.domains.internet)}"
        }
      }
    }
  ]...)

  dns_records = { for key, address in local.addresses : key => address if address.dns != null }

  # Enregistrements libres de l'inventaire, indexés par zone, nom, type et
  # donnée : en changer un le remplace, sans toucher aux autres.
  dns_extra_records = {
    for record in var.dns.records :
    "${coalesce(record.zone, var.domains.internet)}/${record.name}/${record.type}/${record.data}" => merge(record, {
      zone = coalesce(record.zone, var.domains.internet)
    })
  }
  instances = { for instance in var.scaleway_instances : instance.role => merge(instance, { zone = coalesce(instance.zone, local.zone) }) }

  # cloud-init par instance : compte d'administration, clés, sshd durci.
  cloud_init = {
    for role, instance in local.instances : role => templatefile("${path.module}/cloud-init/template.minimal.yaml", {
      admin_user    = var.admin_user.name
      admin_gecos   = var.admin_user.gecos
      password_hash = var.admin_password_hash
      ssh_keys      = [for key in var.scaleway_iam_ssh_keys : "${key.public_key} ${key.name}"]
      hostname      = instance.name
      fqdn          = "${instance.name}.${var.domains.intranet}"
    })
  }
}
