provider "aws" { region = "eu-west-1" }

module "artifacts" {
  source         = "../.."
  environment    = "dev"
  retention_days = 7
}

output "bucket" { value = module.artifacts.bucket_name }
