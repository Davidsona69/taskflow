terraform {
  backend "s3" {
    bucket       = "taskflow-tfstate"
    key          = "taskflow/staging/terraform.tfstate" # every environment has its own state
    region       = "eu-west-1"
    encrypt      = true # state can hold secrets in plain text
    use_lockfile = true # two applies at once would corrupt it
  }
}
