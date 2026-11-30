###############################################################################
# Blocage explicite du CLI HashiCorp Terraform
###############################################################################
# Si vous lisez ce fichier après une erreur « Unsupported Terraform Core
# version » : vous utilisez le CLI HashiCorp Terraform. Le projet est écrit et
# testé pour OpenTofu (https://opentofu.org) : relancer avec `tofu`, ou mieux
# avec scripts/tofu-spoke qui charge le .env et l'inventaire.

terraform {
  required_version = ">= 900.0.0" # Volontaire : neutralisé côté OpenTofu par l'override .tofu.
}
