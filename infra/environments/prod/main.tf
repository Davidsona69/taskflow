provider "aws" { region = "eu-west-1" }

module "artifacts" {
  source         = "../../modules/artifact-store"
  environment    = "prod"
  retention_days = 90
}

output "bucket_name" { value = module.artifacts.bucket_name }
