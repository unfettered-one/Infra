terraform {
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5"
    }
  }
}

provider "cloudflare" {}

resource "cloudflare_r2_bucket" "tfstate" {
  account_id    = var.cloudflare_account_id
  name          = "tfstate-dev"
  location      = "apac"
  storage_class = "Standard"

  lifecycle {
    prevent_destroy = true
  }
}

import {
  to = cloudflare_r2_bucket.tfstate
  id = "tfstate-dev"
}
