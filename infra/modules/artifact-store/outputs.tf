output "bucket_name" {
  description = "Name of the bucket"
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "Full AWS identifier of the bucket, for access rules"
  value       = aws_s3_bucket.this.arn
}
