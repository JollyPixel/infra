# Neutralise opentofu_required.tf : ce fichier `.tofu` n'est lu que par
# OpenTofu, le CLI Terraform l'ignore.
terraform {
  required_version = ">= 1.12"
}
