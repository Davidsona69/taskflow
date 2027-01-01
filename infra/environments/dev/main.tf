provider "aws" { region = "eu-west-1" }

module "artifacts" {
  source         = "../../modules/artifact-store"
  environment    = "dev"
  retention_days = 7
}

output "bucket_name" { value = module.artifacts.bucket_name }
