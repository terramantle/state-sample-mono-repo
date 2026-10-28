variable "localstack_endpoint" {
  description = "LocalStack edge endpoint - see ../docker-compose.yml."
  type        = string
  default     = "http://localhost:4566"
}

# Dead credentials, pointed at LocalStack. The skip_* flags stop the provider
# calling the real STS/IMDS at configure time, which these keys would fail.
provider "aws" {
  region     = "eu-west-2"
  access_key = "test"
  secret_key = "test"

  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
  s3_use_path_style           = true

  default_tags {
    tags = {
      ManagedBy = "opentofu"
      Fixture   = "tf-tests-network"
    }
  }

  endpoints {
    acm            = var.localstack_endpoint
    cloudwatchlogs = var.localstack_endpoint
    ec2            = var.localstack_endpoint
    iam            = var.localstack_endpoint
    route53        = var.localstack_endpoint
    s3             = var.localstack_endpoint
    sts            = var.localstack_endpoint
  }
}
