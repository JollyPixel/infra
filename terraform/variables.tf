###############################################################################
# Inventaire : configuration.tfvars.json à la racine du dépôt.
# Le code ne porte aucune valeur propre à l'infrastructure.
###############################################################################

variable "client" {
  description = "Propriétaire de l'infrastructure (majuscules)."
  type        = string

  validation {
    condition     = can(regex("^[A-Z0-9]+$", var.client))
    error_message = "client : majuscules et chiffres uniquement."
  }
}

variable "environment" {
  description = "Environnement (DEV, PRD...)."
  type        = string

  validation {
    condition     = can(regex("^[A-Z0-9]+$", var.environment))
    error_message = "environment : majuscules et chiffres uniquement."
  }
}

variable "application" {
  description = "Application portée par l'infrastructure."
  type        = string

  validation {
    condition     = can(regex("^[A-Z0-9]+$", var.application))
    error_message = "application : majuscules et chiffres uniquement."
  }
}

variable "project" {
  description = "Projet Scaleway. name : nom explicite, sinon <client>-<environment>-<application>. iam.permission_sets : droits de la clé API du projet, limités à ce projet."
  type = object({
    name        = optional(string)
    description = optional(string, "")
    iam = optional(object({
      permission_sets = optional(list(string), ["InstancesFullAccess", "SSHKeysFullAccess"])
    }), {})
  })
  default = {}
}

# Clés API : posées par scripts/tofu-spoke depuis le .env (KeePass).
# Éphémères : ni dans le plan, ni dans le state.
variable "scaleway_project_credentials" {
  description = "Clé API du projet (SCW_ACCESS_KEY / SCW_SECRET_KEY) : ressources du projet."
  type = object({
    access_key = string
    secret_key = string
  })
  sensitive = true
  ephemeral = true
}

variable "scaleway_organization_credentials" {
  description = "Clé API d'organisation : crée le projet, son application IAM, sa politique et sa clé."
  type = object({
    access_key = string
    secret_key = string
  })
  sensitive = true
  ephemeral = true
}

variable "domains" {
  description = "Domaines : internet (public), intranet (interne), extranet (externe), technical (technique)."
  type = object({
    internet  = string
    intranet  = string
    extranet  = string
    technical = string
  })
}

variable "region" {
  description = "Région Scaleway et ses zones ; la première zone est la zone par défaut."
  type = object({
    code  = string
    zones = list(string)
  })

  validation {
    condition     = length(var.region.zones) > 0 && alltrue([for zone in var.region.zones : startswith(zone, "${var.region.code}-")])
    error_message = "region.zones : au moins une zone, toutes dans region.code."
  }
}

variable "tags" {
  description = "Tags ajoutés à toutes les ressources (clé = valeur)."
  type        = map(string)
  default     = {}
}

variable "admin_user" {
  description = "Compte d'administration posé par cloud-init (utilisateur par défaut des instances)."
  type = object({
    name  = string
    gecos = string
  })
}

# Posée par scripts/tofu-spoke à partir du mot de passe rangé dans KeePass
# (ADMIN_CONSOLE_PASSWORD du .env) : seule l'empreinte arrive ici. Elle est
# écrite dans les données de démarrage de l'instance et dans le state.
variable "admin_password_hash" {
  description = "Empreinte (crypt SHA-512) du mot de passe du compte d'administration, pour la console série. Vide : compte sans mot de passe."
  type        = string
  default     = ""
  sensitive   = true

  validation {
    condition     = var.admin_password_hash == "" || startswith(var.admin_password_hash, "$6$")
    error_message = "admin_password_hash : empreinte crypt SHA-512 attendue ($6$...), jamais un mot de passe en clair."
  }
}

variable "scaleway_iam_ssh_keys" {
  description = "Clés SSH publiques des administrateurs : enregistrées dans le projet et autorisées sur le compte d'administration."
  type = list(object({
    role       = string
    name       = string
    public_key = string
  }))

  validation {
    condition     = length(distinct(var.scaleway_iam_ssh_keys[*].role)) == length(var.scaleway_iam_ssh_keys)
    error_message = "scaleway_iam_ssh_keys : un rôle ne se déclare qu'une fois."
  }

  validation {
    condition = alltrue([
      for key in var.scaleway_iam_ssh_keys : can(regex("^(ecdsa-sha2-nistp(256|384|521)|ssh-ed25519|sk-ssh-ed25519@openssh\\.com|sk-ecdsa-sha2-nistp256@openssh\\.com) [A-Za-z0-9+/=]+$", key.public_key))
    ])
    error_message = "scaleway_iam_ssh_keys : clé ECDSA ou Ed25519 attendue, au format « type base64 » sans commentaire (le dépôt est public : pas d'adresse de courriel)."
  }
}

variable "dns" {
  description = <<-EOT
    DNS Scaleway. project : nom du projet qui porte les zones (commun à plusieurs projets, géré par la clé d'organisation).
    records : enregistrements sans lien avec une adresse dédiée (site hébergé ailleurs, courriel, vérifications) ;
    zone : zone DNS (défaut : domaine public), name : nom dans la zone ("" pour la racine), type, data,
    ttl (défaut 3600), priority (MX seulement).
  EOT
  type = object({
    project = optional(string, "default")
    records = optional(list(object({
      zone     = optional(string)
      name     = string
      type     = string
      data     = string
      ttl      = optional(number, 3600)
      priority = optional(number)
    })), [])
  })
  default = {}

  validation {
    condition = alltrue([
      for record in var.dns.records : contains(["A", "AAAA", "CNAME", "MX", "TXT", "CAA"], record.type)
    ])
    error_message = "dns.records : type A, AAAA, CNAME, MX, TXT ou CAA."
  }

  validation {
    condition = alltrue([
      for record in var.dns.records : (record.type == "MX") == (record.priority != null)
    ])
    error_message = "dns.records : priority est obligatoire pour un MX, et réservée aux MX."
  }
}

variable "scaleway_public_ips" {
  description = <<-EOT
    IP flexibles, commandées indépendamment des instances : une instance se remplace sans libérer son IP.
    type : routed_ipv6 (un bloc /64) ou routed_ipv4.
    id : reprise d'une IP existante (<zone>/<uuid> ou uuid) ; elle est alors lue, jamais créée ni supprimée.
    Une IP créée ici est protégée contre la suppression : une adresse libérée ne se récupère pas.
    addresses : adresses dédiées prises dans le bloc IPv6. host : rang de l'adresse dans le bloc (16 donne <bloc>::10).
    dns : enregistrement AAAA de l'adresse ; zone : zone DNS (défaut : domaine public), name : nom dans la zone.
  EOT
  type = list(object({
    role = string
    type = optional(string, "routed_ipv6")
    zone = optional(string)
    id   = optional(string)
    addresses = optional(list(object({
      role    = string
      host    = number
      comment = optional(string, "")
      dns = optional(object({
        name = string
        zone = optional(string)
        ttl  = optional(number, 300)
      }))
    })), [])
  }))
  default = []

  validation {
    condition     = alltrue([for ip in var.scaleway_public_ips : contains(["routed_ipv6", "routed_ipv4"], ip.type)])
    error_message = "scaleway_public_ips : type routed_ipv6 ou routed_ipv4."
  }

  validation {
    condition     = length(distinct(var.scaleway_public_ips[*].role)) == length(var.scaleway_public_ips)
    error_message = "scaleway_public_ips : un rôle ne se déclare qu'une fois."
  }

  validation {
    condition     = alltrue([for ip in var.scaleway_public_ips : length(ip.addresses) == 0 || ip.type == "routed_ipv6"])
    error_message = "scaleway_public_ips : addresses ne s'emploie qu'avec un bloc routed_ipv6."
  }

  validation {
    condition = alltrue([
      for ip in var.scaleway_public_ips :
      length(distinct(ip.addresses[*].role)) == length(ip.addresses) && length(distinct(ip.addresses[*].host)) == length(ip.addresses)
    ])
    error_message = "scaleway_public_ips : dans un bloc, chaque adresse a un rôle et un rang (host) qui lui sont propres."
  }

  # Rang 0 : adresse du bloc lui-même (anycast des routeurs). Au-delà de
  # 65535 : hors du dernier groupe, où l'adresse automatique de l'instance
  # ne se trouve jamais.
  validation {
    condition     = alltrue(flatten([for ip in var.scaleway_public_ips : [for address in ip.addresses : address.host >= 1 && address.host <= 65535 && floor(address.host) == address.host]]))
    error_message = "scaleway_public_ips : host est un entier de 1 à 65535."
  }
}

variable "scaleway_instances" {
  description = <<-EOT
    Instances. image : label de la marketplace Scaleway ; public_ip_roles : rôles de scaleway_public_ips.
    ssh_sources : plages autorisées en entrée sur le port SSH. Liste vide : SSH public fermé, l'accès se fait par le
    tunnel d'administration (vars.wireguard), qu'Ansible emprunte alors lui aussi.
    inbound_rules : autres ports ouverts en entrée. protocol : TCP ou UDP ; port : un port ; sources : plages autorisées.
    address_role : adresse dédiée (rôle d'une entrée addresses) à laquelle le port est réservé. Le security group filtre par
    source et par port, pas par adresse de destination : cette restriction est posée par le pare-feu de l'OS (Ansible).
    vars : variables d'hôte transmises telles quelles à Ansible (services de l'instance : wireguard, caddy...).
  EOT
  type = list(object({
    role            = string
    name            = string
    type            = string
    image           = string
    zone            = optional(string)
    public_ip_roles = optional(list(string), [])
    ssh_sources     = optional(list(string), ["::/0"])
    inbound_rules = optional(list(object({
      protocol     = string
      port         = number
      sources      = optional(list(string), ["::/0"])
      address_role = optional(string)
      comment      = optional(string, "")
    })), [])
    vars = optional(any, {})
    root_volume = optional(object({
      volume_type = optional(string, "l_ssd")
      size_in_gb  = optional(number, 20)
    }), {})
    protected = optional(bool, false)
  }))
  default = []

  validation {
    condition     = length(distinct(var.scaleway_instances[*].role)) == length(var.scaleway_instances)
    error_message = "scaleway_instances : un rôle ne se déclare qu'une fois."
  }

  validation {
    condition = alltrue(flatten([
      for instance in var.scaleway_instances : [
        for role in instance.public_ip_roles : contains(var.scaleway_public_ips[*].role, role)
      ]
    ]))
    error_message = "scaleway_instances : public_ip_roles désigne un rôle absent de scaleway_public_ips."
  }

  validation {
    condition = alltrue(flatten([
      for instance in var.scaleway_instances : [
        for rule in instance.inbound_rules : contains(["TCP", "UDP"], rule.protocol) && rule.port >= 1 && rule.port <= 65535 && rule.port != 22
      ]
    ]))
    error_message = "scaleway_instances : inbound_rules attend protocol TCP ou UDP et un port de 1 à 65535 ; le port 22 se règle par ssh_sources."
  }

  # Un address_role qui ne désigne aucune adresse de l'instance donnerait une
  # règle de pare-feu sans adresse de destination, donc ouverte partout.
  validation {
    condition = alltrue(flatten([
      for instance in var.scaleway_instances : [
        for rule in instance.inbound_rules : rule.address_role == null || contains(flatten([
          for ip in var.scaleway_public_ips : ip.addresses[*].role if contains(instance.public_ip_roles, ip.role)
        ]), rule.address_role)
      ]
    ]))
    error_message = "scaleway_instances : address_role d'une règle désigne une adresse dédiée absente des IP de l'instance (scaleway_public_ips[].addresses[].role)."
  }

  # SSH public fermé : il faut un tunnel d'administration pour joindre la machine.
  validation {
    condition = alltrue([
      for instance in var.scaleway_instances : length(instance.ssh_sources) > 0 || can(instance.vars.wireguard.network)
    ])
    error_message = "scaleway_instances : ssh_sources vide sans tunnel d'administration (vars.wireguard.network) rendrait la machine injoignable."
  }
}
