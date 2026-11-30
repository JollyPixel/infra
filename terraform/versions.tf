terraform {
  required_providers {
    scaleway = {
      source  = "scaleway/scaleway"
      version = ">= 2.92.1, < 3.0.0"
    }
  }

  # State local au poste (terraform/terraform.tfstate, jamais versionné) tant
  # que le projet n'a pas de bucket : voir docs/EXPLOITATION.md, « State ».
  backend "local" {}
}
