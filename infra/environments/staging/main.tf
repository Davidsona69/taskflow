provider "aws" { region = "eu-west-1" }

module "artifacts" {
  source         = "../../modules/artifact-store"
  environment    = "staging"
  retention_days = 30
}

output "bucket_name" { value = module.artifacts.bucket_name }
