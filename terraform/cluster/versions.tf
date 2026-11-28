terraform {
  required_version = ">= 1.5"

  required_providers {
    flux = {
      source  = "fluxcd/flux"
      version = "~> 1.7"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.35"
    }
  }
}

provider "flux" {
  kubernetes = {
    config_path = pathexpand(var.kubeconfig_path)
  }
  git = {
    url    = "https://github.com/${var.github_owner}/${var.github_repository}.git"
    branch = var.git_branch
    http = {
      username = "git"
      password = var.github_token
    }
  }
}

provider "kubernetes" {
  config_path = pathexpand(var.kubeconfig_path)
}
