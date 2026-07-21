terraform {
  required_version = ">= 1.5"
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "5.22.0" # latest at time of filing; bug present on all of 5.x
    }
  }
}

# Auth via the CLOUDFLARE_API_TOKEN env var (Account Filter Lists: Edit).
# Token stays out of the repo.
provider "cloudflare" {}
