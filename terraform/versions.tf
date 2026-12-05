terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.71"
    }
  }

  # Remote State: backend.tf.example nach backend.tf kopieren (siehe README).
}
