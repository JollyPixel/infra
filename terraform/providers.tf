# Identité : variables SCW_* du .env (clé lue dans KeePass par kp-env).
# Le projet est créé par ce code : chaque ressource porte explicitement son
# project_id, le projet par défaut de la clé n'est jamais utilisé.
provider "scaleway" {
  region = var.region.code
  zone   = var.region.zones[0]
}
