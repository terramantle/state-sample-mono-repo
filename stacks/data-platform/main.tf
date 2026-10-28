# tf-tests-data-platform - customer-managed keys and secret material.
#
# A realistic data-at-rest layer: a CMK per data domain with rotation and a
# key policy, buckets encrypted with those CMKs, generated credentials in
# Secrets Manager, and SSM parameters that are SecureString rather than String.
#
# This workspace is the one that deliberately puts REAL generated secret
# material into state - that is unavoidable and correct for Secrets Manager and
# random_password, and it is what makes it a useful fixture: the secrets in
# state here are high-entropy generated values, not the hardcoded literals in
# ../insecure-legacy. A secret scanner should treat the two differently.

locals {
  name = "tf-tests-data"

  # One CMK per data domain, rather than one key for everything.
  domains = {
    analytics = { description = "Analytics lake at rest", rotate = true }
    billing   = { description = "Billing records at rest", rotate = true }
    telemetry = { description = "Telemetry archive at rest", rotate = false }
  }
}

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# customer-managed keys
# ---------------------------------------------------------------------------

# Key policy: the account root administers the key, and nothing else is granted
# here. Grants for consumers are added per-service rather than baked in.
data "aws_iam_policy_document" "key" {
  for_each = local.domains

  statement {
    sid    = "AccountRootAdmin"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }

    actions   = ["kms:*"]
    resources = ["*"]
  }

  statement {
    sid    = "AllowS3ServiceUse"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }

    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey",
    ]

    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "kms:CallerAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_kms_key" "domain" {
  for_each = local.domains

  description             = each.value.description
  enable_key_rotation     = each.value.rotate
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.key[each.key].json

  tags = {
    Name   = "${local.name}-${each.key}"
    Domain = each.key
  }
}

resource "aws_kms_alias" "domain" {
  for_each = local.domains

  name          = "alias/${local.name}-${each.key}"
  target_key_id = aws_kms_key.domain[each.key].key_id
}

# ---------------------------------------------------------------------------
# buckets, each encrypted with its domain's CMK
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "domain" {
  for_each = local.domains

  bucket = "${local.name}-${each.key}"
}

resource "aws_s3_bucket_public_access_block" "domain" {
  for_each = local.domains

  bucket = aws_s3_bucket.domain[each.key].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "domain" {
  for_each = local.domains

  bucket = aws_s3_bucket.domain[each.key].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.domain[each.key].arn
    }

    # Cuts KMS request cost and throttling on prefix-heavy workloads.
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "domain" {
  for_each = local.domains

  bucket = aws_s3_bucket.domain[each.key].id

  versioning_configuration {
    status = "Enabled"
  }
}

# Deny any PutObject that is not encrypted with this domain's CMK, so a
# misconfigured client cannot quietly write plaintext.
data "aws_iam_policy_document" "bucket" {
  for_each = local.domains

  statement {
    sid    = "DenyUnencryptedWrites"
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.domain[each.key].arn}/*"]

    condition {
      test     = "StringNotEquals"
      variable = "s3:x-amz-server-side-encryption-aws-kms-key-id"
      values   = [aws_kms_key.domain[each.key].arn]
    }
  }

  statement {
    sid    = "DenyInsecureTransport"
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.domain[each.key].arn,
      "${aws_s3_bucket.domain[each.key].arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "domain" {
  for_each = local.domains

  bucket = aws_s3_bucket.domain[each.key].id
  policy = data.aws_iam_policy_document.bucket[each.key].json

  depends_on = [aws_s3_bucket_public_access_block.domain]
}

# ---------------------------------------------------------------------------
# generated credentials
# ---------------------------------------------------------------------------

# High-entropy and generated, as against the hardcoded literals in
# ../insecure-legacy. The value still lands in state - that is inherent to
# Terraform-managed secrets, not a mistake in this fixture.
resource "random_password" "service" {
  for_each = toset(["analytics-reader", "billing-writer"])

  length           = 40
  special          = true
  override_special = "!#$%&*-_=+:?"
  min_lower        = 4
  min_upper        = 4
  min_numeric      = 4
  min_special      = 2
}

resource "aws_secretsmanager_secret" "service" {
  for_each = random_password.service

  name        = "${local.name}/${each.key}"
  description = "Generated credential for ${each.key}"
  kms_key_id  = aws_kms_key.domain["billing"].arn

  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "service" {
  for_each = random_password.service

  secret_id = aws_secretsmanager_secret.service[each.key].id

  secret_string = jsonencode({
    username = each.key
    password = each.value.result
    # Hostname is under .test so the scanner's endpoint discovery cannot
    # resolve it and will not port-scan it. See ../README.md.
    host = "db.${each.key}.internal.test"
    port = 5432
  })
}

# ---------------------------------------------------------------------------
# SSM parameters - SecureString, with the CMK named explicitly
# ---------------------------------------------------------------------------

resource "aws_ssm_parameter" "connection" {
  for_each = random_password.service

  name   = "/${local.name}/${each.key}/dsn"
  type   = "SecureString"
  key_id = aws_kms_key.domain["billing"].arn

  value = format(
    "postgres://%s:%s@db.%s.internal.test:5432/appdb?sslmode=verify-full",
    each.key,
    each.value.result,
    each.key,
  )
}

# Non-secret config belongs in a plain String parameter - using SecureString
# for everything is as much a smell as using String for a password.
resource "aws_ssm_parameter" "config" {
  for_each = {
    "log_level"       = "info"
    "retention_days"  = "365"
    "analytics_table" = aws_dynamodb_table.catalogue.name
  }

  name  = "/${local.name}/config/${each.key}"
  type  = "String"
  value = each.value
}

# ---------------------------------------------------------------------------
# a CMK-encrypted table, to show the non-default encryption path
# ---------------------------------------------------------------------------

resource "aws_dynamodb_table" "catalogue" {
  name         = "${local.name}-catalogue"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "dataset"

  attribute {
    name = "dataset"
    type = "S"
  }

  server_side_encryption {
    enabled = true
    # Without kms_key_arn this would be the AWS-owned key, which is encrypted
    # but not auditable per-key.
    kms_key_arn = aws_kms_key.domain["analytics"].arn
  }

  point_in_time_recovery {
    enabled = true
  }

  tags = { Name = "${local.name}-catalogue" }
}

# ---------------------------------------------------------------------------
# outputs - nothing secret is exported
# ---------------------------------------------------------------------------

output "kms_key_arns" {
  description = "CMK ARN per data domain."
  value       = { for k, v in aws_kms_key.domain : k => v.arn }
}

output "bucket_names" {
  description = "Bucket per data domain."
  value       = { for k, v in aws_s3_bucket.domain : k => v.bucket }
}

output "secret_arns" {
  description = "Secrets Manager ARNs. The ARN is not sensitive; the value is and is not exported."
  value       = { for k, v in aws_secretsmanager_secret.service : k => v.arn }
}

output "catalogue_table_name" {
  description = "CMK-encrypted DynamoDB table."
  value       = aws_dynamodb_table.catalogue.name
}
