terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket       = "idp-poc-tfstate-753654067992"
    key          = "dev/terraform.tfstate"
    region       = "eu-west-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = "eu-west-2"

  default_tags {
    tags = {
      project     = "idp-poc"
      environment = "dev"
      managed_by  = "terraform"
      repo        = "idp-poc-everything-as-code"
    }
  }
}

module "environment" {
  source = "../../modules/environment"

  environment        = "dev"
  vpc_cidr           = "10.10.0.0/16"
  log_retention_days = 14

  tags = {
    project = "idp-poc"
    owner   = "platform-team"
  }
}

output "vpc_id" {
  value = module.environment.vpc_id
}

output "data_bucket_name" {
  value = module.environment.data_bucket_name
}
