# L'inventaire modèle passe les types et les contrôles de variables.tf, et le
# plan se calcule sans compte Scaleway (providers simulés). Seuls les espaces
# réservés que les contrôles refusent sont remplacés ici, par des valeurs
# fictives.
#
#   tofu -chdir=terraform test -var-file=../configuration.tfvars.json.example

# Le provider refuse un identifiant qui n'a pas la forme d'un UUID, et les
# adresses dédiées se calculent dans le bloc d'une IP flexible.
mock_provider "scaleway" {
  mock_resource "scaleway_instance_ip" {
    defaults = { prefix = "2001:db8:0:1::/64", address = "2001:db8:0:1::1" }
  }
}

mock_provider "scaleway" {
  alias = "organization"

  mock_resource "scaleway_account_project" {
    defaults = { id = "00000000-0000-0000-0000-000000000000" }
  }
  mock_resource "scaleway_iam_application" {
    defaults = { id = "00000000-0000-0000-0000-000000000000" }
  }
  mock_data "scaleway_account_project" {
    defaults = { id = "00000000-0000-0000-0000-000000000000" }
  }
}

variables {
  client      = "EXEMPLE"
  environment = "DEV"
  application = "APP"
  scaleway_iam_ssh_keys = [{
    role       = "ADM1"
    name       = "prenom.nom"
    public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
  }]
  scaleway_project_credentials      = { access_key = "SCWXXXXXXXXXXXXXXXXX", secret_key = "00000000-0000-0000-0000-000000000000" }
  scaleway_organization_credentials = { access_key = "SCWXXXXXXXXXXXXXXXXX", secret_key = "00000000-0000-0000-0000-000000000000" }
}

run "example_inventory_plans" {
  command = plan
}
