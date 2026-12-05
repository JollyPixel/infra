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
# IP flexibles : commandées indépendamment des instances
#
# L'IP est une ressource autonome ; l'instance ne fait que s'y attacher
# (ip_ids). Remplacer ou supprimer l'instance ne libère jamais l'adresse.
###############################################################################

resource "scaleway_instance_ip" "this" {
  for_each = { for role, ip in local.public_ips : role => ip if ip.id == null }

  type       = each.value.type
  zone       = each.value.zone
  project_id = scaleway_account_project.this.id
  tags       = concat(local.tags, ["role=${each.key}"])

  lifecycle {
    # Une adresse publique libérée ne se récupère pas, et le DNS la désigne :
    # retirer une IP de l'inventaire fait échouer le plan, volontairement.
    # Pour s'en séparer vraiment : la sortir du state (state rm) puis la
    # supprimer dans la console, ou lever cette protection le temps d'un apply.
    prevent_destroy = true
  }
}

# Reprise : IP existante désignée par son id, lue et jamais modifiée.
data "scaleway_instance_ip" "external" {
  for_each = { for role, ip in local.public_ips : role => ip if ip.id != null }

  id = each.value.id
}

###############################################################################
# DNS : un enregistrement AAAA par adresse dédiée
#
# Les zones vivent dans un projet commun à plusieurs projets (dns.project) :
# elles relèvent de la clé d'organisation, pas de celle du projet.
###############################################################################

data "scaleway_account_project" "dns" {
  provider = scaleway.organization

  name = var.dns.project
}

resource "scaleway_domain_record" "this" {
  for_each = local.dns_records
  provider = scaleway.organization

  dns_zone   = each.value.dns.zone
  name       = each.value.dns.name
  type       = "AAAA"
  data       = each.value.address
  ttl        = each.value.dns.ttl
  project_id = data.scaleway_account_project.dns.id
}

# Enregistrements libres (dns.records) : site hébergé ailleurs, courriel,
# vérifications de propriété. Seuls ceux de l'inventaire sont gérés ici ; les
# autres enregistrements de la zone ne sont pas touchés.
resource "scaleway_domain_record" "extra" {
  for_each = local.dns_extra_records
  provider = scaleway.organization

  dns_zone   = each.value.zone
  name       = each.value.name
  type       = each.value.type
  data       = each.value.data
  ttl        = each.value.ttl
  priority   = each.value.priority
  project_id = data.scaleway_account_project.dns.id
}

###############################################################################
# Security group : tout est refusé en entrée, sauf SSH et ICMP
###############################################################################

resource "scaleway_instance_security_group" "this" {
  for_each = local.instances

  name        = "${each.value.name}.security-group"
  description = "Entrée refusée par défaut ; SSH, ICMP et ports de l'inventaire autorisés."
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

  # Ports de l'inventaire (inbound_rules), à la suite : l'ordre des règles
  # existantes ne change pas.
  dynamic "inbound_rule" {
    for_each = flatten([
      for rule in each.value.inbound_rules : [
        for source in rule.sources : { protocol = rule.protocol, port = rule.port, ip_range = source }
      ]
    ])
    content {
      action   = "accept"
      protocol = inbound_rule.value.protocol
      port     = inbound_rule.value.port
      ip_range = inbound_rule.value.ip_range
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
  ip_ids            = [for role in each.value.public_ip_roles : local.ips[role].id]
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
