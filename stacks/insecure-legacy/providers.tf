variable "localstack_endpoint" {
  description = "LocalStack edge endpoint - see ../docker-compose.yml."
  type        = string
  default     = "http://localhost:4566"
}

# trufflehog bait: AWS static credentials. Not a real key pair - a random
# string in the AKIA shape, because trufflehog denylists the AWS docs example
# key and would not fire on it.
#
# Everything is pointed at LocalStack so this applies against a throwaway fake
# account. The skip_* flags stop the provider calling the real STS/IMDS at
# configure time, which these dead keys would fail.
provider "aws" {
  region     = "eu-west-2"
  access_key = "AKIA4XJ7QZPL2VNDK3WM"
  secret_key = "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"

  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
  s3_use_path_style           = true

  endpoints {
    cloudwatchlogs = var.localstack_endpoint
    dynamodb       = var.localstack_endpoint
    ec2            = var.localstack_endpoint
    iam            = var.localstack_endpoint
    s3             = var.localstack_endpoint
    sns            = var.localstack_endpoint
    sqs            = var.localstack_endpoint
    ssm            = var.localstack_endpoint
    sts            = var.localstack_endpoint
  }
}
