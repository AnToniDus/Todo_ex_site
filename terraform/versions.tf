terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  name       = var.project
  account_id = data.aws_caller_identity.current.account_id
  azs        = slice(data.aws_availability_zones.available.names, 0, 2)

  # Application source lives in the repository root (one level above terraform/)
  app_dir = abspath("${path.module}/..")

  # Files that affect the Docker image. Any change here -> new image tag -> rebuild -> rolling instance refresh.
  app_files = sort(fileset(local.app_dir, "{src/**,Dockerfile,nginx.conf,.dockerignore,package.json,package-lock.json,index.html,vite.config.ts,tsconfig.json,tsconfig.node.json}"))
  app_hash  = sha1(join("", [for f in local.app_files : filesha1("${local.app_dir}/${f}")]))
  image_tag = substr(local.app_hash, 0, 12)

  # Used to pick the right shell for the build script (PowerShell on Windows, bash elsewhere)
  is_windows = length(regexall("^[A-Za-z]:", local.app_dir)) > 0
}
