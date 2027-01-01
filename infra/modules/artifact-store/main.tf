# A private, encrypted bucket for build results, which keeps old versions for a while.
locals {
  name = "taskflow-artifacts-${var.environment}"
  tags = {
    Project     = "taskflow"
    Environment = var.environment
    ManagedBy   = "terraform"
    CostCentre  = "platform" # used for the cost work in Session 16
  }
}

resource "aws_s3_bucket" "this" {
  #checkov:skip=CKV_AWS_18:Access logs need a second bucket, which build results are not worth
  #checkov:skip=CKV_AWS_144:Build results can be built again, so one region is enough
  #checkov:skip=CKV_AWS_145:AES256 is the manual's choice. A KMS key costs money and protects no secret here
  #checkov:skip=CKV2_AWS_62:Nothing reacts to new files in this bucket
  bucket = local.name
  tags   = local.tags
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    id     = "expire-old-versions"
    status = "Enabled"
    filter {} # every file
    noncurrent_version_expiration { noncurrent_days = var.retention_days }
    abort_incomplete_multipart_upload { days_after_initiation = 7 }
  }
}
