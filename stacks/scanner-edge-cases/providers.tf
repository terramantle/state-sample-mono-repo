variable "localstack_endpoint" {
  description = "LocalStack edge endpoint - see ../docker-compose.yml."
  type        = string
  default     = "http://localhost:4566"
}

# Default provider.
provider "aws" {
  region     = "eu-west-2"
  access_key = "test"
  secret_key = "test"

  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
  s3_use_path_style           = true

  endpoints {
    dynamodb = var.localstack_endpoint
    ec2      = var.localstack_endpoint
    iam      = var.localstack_endpoint
    s3       = var.localstack_endpoint
    sns      = var.localstack_endpoint
    sqs      = var.localstack_endpoint
    ssm      = var.localstack_endpoint
    sts      = var.localstack_endpoint
  }
}

# TWO aliased providers of the same type, in a second region each.
#
# This is deliberate coverage, not decoration. The state scanner's provider
# extraction regex-matches the quoted provider address and keeps only the last
# two path segments, so the alias is DISCARDED: all three providers here
# collapse to one {namespace=hashicorp, type=aws} ref. Only dedupe-to-one is
# unit-tested today; two DIFFERENT aliases of the same type in one state is
# not. See ../README.md "What each fixture is for".
provider "aws" {
  alias  = "ireland"
  region = "eu-west-1"

  access_key = "test"
  secret_key = "test"

  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
  s3_use_path_style           = true

  endpoints {
    s3  = var.localstack_endpoint
    sqs = var.localstack_endpoint
    sts = var.localstack_endpoint
  }
}

provider "aws" {
  alias  = "frankfurt"
  region = "eu-central-1"

  access_key = "test"
  secret_key = "test"

  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  skip_region_validation      = true
  s3_use_path_style           = true

  endpoints {
    s3  = var.localstack_endpoint
    sqs = var.localstack_endpoint
    sts = var.localstack_endpoint
  }
}
