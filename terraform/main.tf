###############################################################################
# Projet Scaleway
###############################################################################

resource "scaleway_account_project" "this" {
  provider = scaleway.organization

  name        = local.project_name
  description = var.project.description

  lifecycle {
    # Supprimer le projet supprime tout ce qu'il porte.
    prevent_destroy = true
  }
}

###############################################################################
# Clé API du projet : application IAM, politique limitée au projet, clé
###############################################################################

resource "scaleway_iam_application" "project" {
  provider = scaleway.organization

  name        = "${local.project_name}.opentofu"
  description = "OpenTofu et Ansible du projet ${local.project_name} (dépôt infra)."
  tags        = local.tags
}

resource "scaleway_iam_policy" "project" {
  provider = scaleway.organization

  name           = "${local.project_name}.opentofu"
  description    = "Droits de l'application ${scaleway_iam_application.project.name}, limités au projet ${local.project_name}."
  application_id = scaleway_iam_application.project.id
  tags           = local.tags

  rule {
    project_ids          = [scaleway_account_project.this.id]
    permission_set_names = var.project.iam.permission_sets
  }
}

# /!\ La clé secrète est écrite dans le state : il reste local, en 600,
# jamais versionné. Elle se range dans KeePass par scripts/kp-project-key.
resource "scaleway_iam_api_key" "project" {
  provider = scaleway.organization

  application_id     = scaleway_iam_application.project.id
  description        = "${local.project_name} : OpenTofu et Ansible (dépôt infra)"
  default_project_id = scaleway_account_project.this.id

  depends_on = [scaleway_iam_policy.project]
}

###############################################################################
# Clés SSH des administrateurs, enregistrées dans le projet
###############################################################################

resource "scaleway_iam_ssh_key" "this" {
  for_each = local.ssh_keys

  name       = each.value.name
  public_key = each.value.public_key
  project_id = scaleway_account_project.this.id
}

###############################################################################
# IP flexibles
###############################################################################

resource "scaleway_instance_ip" "this" {
  for_each = local.public_ips

  type       = each.value.type
  zone       = each.value.zone
  project_id = scaleway_account_project.this.id
  tags       = concat(local.tags, ["role=${each.key}"])
}

###############################################################################
# Security group : tout est refusé en entrée, sauf SSH et ICMP
###############################################################################

resource "scaleway_instance_security_group" "this" {
  for_each = local.instances

  name        = "${each.value.name}.security-group"
  description = "Entrée refusée par défaut ; SSH et ICMP autorisés."
  zone        = each.value.zone
  project_id  = scaleway_account_project.this.id

  stateful                = true
  inbound_default_policy  = "drop"
  outbound_default_policy = "accept"
  enable_default_security = true # SMTP sortant bloqué

  dynamic "inbound_rule" {
    for_each = each.value.ssh_sources
    content {
      action   = "accept"
      protocol = "TCP"
      port     = 22
      ip_range = inbound_rule.value
    }
  }

  # ICMP : indispensable en IPv6 (découverte du MTU).
  dynamic "inbound_rule" {
    for_each = ["::/0", "0.0.0.0/0"]
    content {
      action   = "accept"
      protocol = "ICMP"
      ip_range = inbound_rule.value
    }
  }

  tags = concat(local.tags, ["role=${each.key}"])
}

###############################################################################
# Instances
###############################################################################

resource "scaleway_instance_server" "this" {
  for_each = local.instances

  name       = each.value.name
  type       = each.value.type
  image      = each.value.image
  zone       = each.value.zone
  project_id = scaleway_account_project.this.id

  security_group_id = scaleway_instance_security_group.this[each.key].id
  ip_ids            = [for role in each.value.public_ip_roles : scaleway_instance_ip.this[role].id]
  enable_dynamic_ip = false
  protected         = each.value.protected

  root_volume {
    volume_type           = each.value.root_volume.volume_type
    size_in_gb            = each.value.root_volume.size_in_gb
    delete_on_termination = true
  }

  user_data = {
    cloud-init = local.cloud_init[each.key]
  }

  tags = concat(local.tags, ["role=${each.key}"])

  # Les clés du projet sont lues par l'image au premier démarrage.
  depends_on = [scaleway_iam_ssh_key.this]

  lifecycle {
    # cloud-init n'agit qu'au PREMIER démarrage : une évolution du modèle ne
    # touche pas une instance existante. Réappliquer : `-replace` de l'instance.
    # L'image est un label mouvant (dernière version publiée).
    ignore_changes = [image, user_data]
  }
}
