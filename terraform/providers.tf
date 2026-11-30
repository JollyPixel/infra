# Deux identités, moindre privilège :
#   - scaleway (défaut) : clé du PROJET, limitée au projet ; elle pose clés
#     SSH, IP, security groups et instances. Chaque ressource porte
#     explicitement son project_id.
#   - scaleway.organization : clé d'ORGANISATION ; elle seule crée le projet,
#     son application IAM, sa politique et sa clé API.
# Les clés arrivent par variables éphémères (scripts/tofu-spoke), jamais par
# les SCW_* de l'environnement, que le provider ferait primer sur ce bloc.
# Au tout premier apply, la clé du projet n'existe pas encore : les deux
# identités sont la clé d'organisation (docs/EXPLOITATION.md).
provider "scaleway" {
  access_key = var.scaleway_project_credentials.access_key
  secret_key = var.scaleway_project_credentials.secret_key
  region     = var.region.code
  zone       = var.region.zones[0]
}

provider "scaleway" {
  alias      = "organization"
  access_key = var.scaleway_organization_credentials.access_key
  secret_key = var.scaleway_organization_credentials.secret_key
  region     = var.region.code
  zone       = var.region.zones[0]
}
