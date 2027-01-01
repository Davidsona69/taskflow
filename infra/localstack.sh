# Source this to point Terraform and the aws command at LocalStack, a stand-in for AWS on this machine.
# The Terraform code itself never mentions LocalStack, so it runs unchanged against real AWS.
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=eu-west-1
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_ENDPOINT_URL_S3=http://s3.localhost.localstack.cloud:4566
export AWS_REQUEST_CHECKSUM_CALCULATION=when_required AWS_RESPONSE_CHECKSUM_VALIDATION=when_required
# Version 3, which the manual names, never reports one lifecycle setting that the AWS provider waits for.
docker run -d --name localstack -p 4566:4566 localstack/localstack:4.14.0 >/dev/null
for _ in $(seq 60); do curl -fs http://localhost:4566/_localstack/health >/dev/null && break; sleep 1; done
aws s3 mb s3://taskflow-tfstate >/dev/null # the state bucket has to exist before the first init
aws s3api put-bucket-versioning --bucket taskflow-tfstate --versioning-configuration Status=Enabled # old states can be restored
