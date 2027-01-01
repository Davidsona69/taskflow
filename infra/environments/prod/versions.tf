terraform {
  required_version = "~> 1.10" # 1.10 is the first version that can lock state in S3 by itself
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 5.40" }
  }
}
