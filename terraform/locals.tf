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
  instances  = { for instance in var.scaleway_instances : instance.role => merge(instance, { zone = coalesce(instance.zone, local.zone) }) }

  # cloud-init par instance : compte d'administration, clés, sshd durci.
  cloud_init = {
    for role, instance in local.instances : role => templatefile("${path.module}/cloud-init/template.minimal.yaml", {
      admin_user  = var.admin_user.name
      admin_gecos = var.admin_user.gecos
      ssh_keys    = [for key in var.scaleway_iam_ssh_keys : "${key.public_key} ${key.name}"]
      hostname    = instance.name
      fqdn        = "${instance.name}.${var.domains.intranet}"
    })
  }
}
