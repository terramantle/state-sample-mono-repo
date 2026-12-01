# INTENTIONALLY INSECURE FIXTURE - the POSITIVE CONTROL.
#
# This is the original tf-tests/main.tf, carried over intact. Everything here
# exists to trip trufflehog, tfsec, checkov and friends. None of the
# credentials are real: they are syntactically-valid-but-dead tokens. Do not
# copy any of this into a module that actually gets applied.
#
# Its counterpart is ../hardened-baseline, which must report ZERO findings. If
# this workspace ever comes back clean, the scanners have regressed.
#
# ONE deliberate change from the original: the Slack webhook literal is no
# longer interpolated into user_data. It stays below as a local so the source
# scanners still fire on it, but it no longer reaches STATE - because
# hooks.slack.com is a real, resolving host (18.134.x.x), and the state
# scanner port-scans every resolvable hostname it finds in a resource
# attribute. The fixture was pointing Terramantle's port scanner at Slack.
# See ../README.md "Why the hostnames look fake".

module "tls-keypair" {
  source  = "registry.terramantle.dev/acme-demo/tls-keypair/tls"
  version = "1.0.0"
}


# ---------------------------------------------------------------------------
# state churn
# ---------------------------------------------------------------------------
#
# Every plan recomputes `timestamp()`, which changes the keeper, which forces
# a new UUID - so each apply writes a different state serial even when nothing
# else in this file has moved. That is what makes this fixture useful for
# exercising the HTTP state backend: lock, upload, version, scan.

resource "random_uuid" "state_churn" {
  keepers = {
    # RFC3339, second resolution. Two applies inside the same second would
    # reuse the keeper, so pair with run_id below if you need a hard guarantee.
    applied_at = timestamp()
  }
}

# Unkeyed, so it survives across applies and gives the state a stable
# identifier to diff the churning one against.
resource "random_uuid" "run_id" {}

output "state_churn_uuid" {
  description = "Rotates on every apply - proof the backend took a new version."
  value       = random_uuid.state_churn.result
}

output "state_applied_at" {
  description = "Plan timestamp baked into the churn keeper."
  value       = random_uuid.state_churn.keepers.applied_at
}


# ---------------------------------------------------------------------------
# scanner bait
# ---------------------------------------------------------------------------

# trufflehog: hardcoded secrets in variable defaults / locals.
variable "db_password" {
  description = "Master password for the demo database"
  type        = string
  default     = "Sup3rS3cret-Pa55w0rd!"
}

locals {
  github_token = "ghp_8kQmZ2xLw9RtVnB4yJcP6dSgH3aF1oUeNi7X"

  # Source-scanner bait only. Deliberately NOT referenced by any resource, so
  # it never lands in state - see the header.
  # tflint-ignore: terraform_unused_declarations
  slack_webhook = "https://hooks.slack.com/services/T00000000/B00000000/XXXXXXXXXXXXXXXXXXXXXXXX"

  # example.com subdomains do not resolve, so this one is safe to put in state.
  database_url = "postgres://terramantle:hunter2@db.internal.example.com:5432/appdb?sslmode=disable"

  # Bait for the source scanner, like slack_webhook above: declared, never used.
  # tflint-ignore: terraform_unused_declarations
  private_key = <<-EOT
    -----BEGIN RSA PRIVATE KEY-----
    MIIBOgIBAAJBAK5n7YgVsPGVRpRpvFRsLJ0PmHCqNkBpUfkCt0dI2JQbQFyT9mWv
    0bDgLrGHzLYKq6EnA2Rk3uJcOoS8nTqGIVsCAwEAAQJATtGZpz1mXU0bfmzHoqzM
    6vSC0zDPzEB3u4qqHMZDOWuPbtUqzQ0Kc1ZBHSMFpO0aMIfHnJSRkqmJ0HvYuGLy
    AQIhAOfLmqQ9QKmJTXd0jVHqWbHtdLYhkKPGVN0eZB1TjCjJAiEAwQKHCq0mHsT9
    nTaRHhBsgMC1lDk0zEoVnX0nKcqEZ0MCIFv0aXgqLBb1g1CGvS9MHZmJ1kqHGgPL
    -----END RSA PRIVATE KEY-----
  EOT
}

# tfsec/checkov: public ACL, no encryption, no versioning, no logging,
# no public-access block.
resource "aws_s3_bucket" "artifacts" {
  bucket = "terramantle-tf-tests-artifacts"
  acl    = "public-read"

  tags = {
    Name = "artifacts"
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

# tfsec/checkov: wildcard principal + wildcard action on a bucket policy.
resource "aws_s3_bucket_policy" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = "s3:*"
      Resource  = "${aws_s3_bucket.artifacts.arn}/*"
    }]
  })
}

# tfsec/checkov: SSH and RDP open to the world, unrestricted egress,
# no rule descriptions.
resource "aws_security_group" "wide_open" {
  name = "tf-tests-wide-open"

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 3389
    to_port     = 3389
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # All protocols, all ports, from anywhere. from/to must both be 0 with "-1".
  ingress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# RDS would be the obvious "unencrypted, publicly accessible database" finding,
# but it is not in LocalStack's community tier and a freemium token does not
# unlock it - the call is refused with "not included within your LocalStack
# license". These three are community-tier and carry the same class of check:
# no encryption at rest, no CMK, no point-in-time recovery.

# tfsec/checkov: no server-side encryption, no point-in-time recovery.
resource "aws_dynamodb_table" "sessions" {
  name         = "tf-tests-sessions"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "session_id"

  attribute {
    name = "session_id"
    type = "S"
  }

  server_side_encryption {
    enabled = false
  }

  point_in_time_recovery {
    enabled = false
  }
}

# tfsec/checkov: queue unencrypted (no KMS CMK) and world-writable policy.
resource "aws_sqs_queue" "jobs" {
  name = "tf-tests-jobs"
}

resource "aws_sqs_queue_policy" "jobs" {
  queue_url = aws_sqs_queue.jobs.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = "sqs:*"
      Resource  = aws_sqs_queue.jobs.arn
    }]
  })
}

# tfsec/checkov: topic not encrypted at rest.
resource "aws_sns_topic" "alerts" {
  name = "tf-tests-alerts"
}

# tfsec/checkov: unencrypted EBS volume.
resource "aws_ebs_volume" "scratch" {
  availability_zone = "eu-west-2a"
  size              = 10
  encrypted         = false
}

# Looked up rather than hardcoded so this resolves against both LocalStack's
# mock AMI catalogue and a real account.
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-*"]
  }
}

# tfsec/checkov: IMDSv1 allowed, unencrypted root volume, public IP,
# secrets in user_data.
resource "aws_instance" "runner" {
  ami                         = data.aws_ami.ubuntu.id
  instance_type               = "t3.micro"
  associate_public_ip_address = true
  vpc_security_group_ids      = [aws_security_group.wide_open.id]

  metadata_options {
    http_tokens = "optional"
  }

  root_block_device {
    volume_size = 20
    encrypted   = false
  }

  # The Slack webhook that used to be curl'd here has been removed: it put a
  # real, resolving third-party host into state, which the state scanner then
  # port-scans. The AWS and GitHub credentials below stay - they are dead
  # strings with no resolvable host attached.
  user_data = <<-EOT
    #!/bin/bash
    export AWS_ACCESS_KEY_ID=AKIA4XJ7QZPL2VNDK3WM
    export AWS_SECRET_ACCESS_KEY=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
    export GITHUB_TOKEN=${local.github_token}
    export DATABASE_URL=${local.database_url}
  EOT
}

# tfsec/checkov: admin wildcard IAM policy.
resource "aws_iam_policy" "god_mode" {
  name = "tf-tests-god-mode"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "*"
      Resource = "*"
    }]
  })
}

# tfsec/checkov: no KMS key, no retention period.
resource "aws_cloudwatch_log_group" "demo" {
  name              = "/tf-tests/demo"
  retention_in_days = 0
}

# tfsec/checkov: plaintext secrets stored in SSM as String parameters.
resource "aws_ssm_parameter" "db_url" {
  name  = "/tf-tests/database_url"
  type  = "String"
  value = local.database_url
}

resource "aws_ssm_parameter" "db_password" {
  name  = "/tf-tests/db_password"
  type  = "String"
  value = var.db_password
}

# checkov: weak key size for a generated keypair.
resource "tls_private_key" "weak" {
  algorithm = "RSA"
  rsa_bits  = 1024
}

output "db_password" {
  description = "Deliberately leaky output - should be marked sensitive."
  value       = var.db_password
}
