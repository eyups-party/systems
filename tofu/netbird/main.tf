terraform {
  required_version = ">= 1.13.0"

  required_providers {
    netbird = {
      source  = "netbirdio/netbird"
      version = "0.0.11"
    }
  }

  backend "s3" {
    bucket                      = var.state_bucket
    key                         = "netbird/terraform.tfstate"
    region                      = "auto"
    endpoints                   = { s3 = var.state_endpoint }
    use_lockfile                = true
    use_path_style              = true
    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
  }

  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

variable "state_bucket" {
  description = "Private Cloudflare R2 bucket for NetBird state"
  type        = string
}

variable "state_endpoint" {
  description = "HTTPS S3 endpoint of the Cloudflare R2 account"
  type        = string
}

variable "state_passphrase" {
  description = "Passphrase for encrypting NetBird state and saved plans"
  type        = string
  sensitive   = true
  ephemeral   = true
}
