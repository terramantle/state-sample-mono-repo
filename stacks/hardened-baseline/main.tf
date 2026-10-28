# tf-tests-hardened-baseline - the NEGATIVE CONTROL.
#
# This workspace exists to produce ZERO findings. Every other fixture here is
# bait of some kind, which means a false-positive regression in the scanners
# would have been invisible: there was nothing that was supposed to come back
# clean. This is that thing.
#
# Rules for editing this file:
#
#   1. No secret-shaped string literals. No keys, tokens, passwords,
#      connection strings, PEM blocks - not even dead ones.
#   2. No resolvable hostnames in any resource attribute. The state scanner
#      resolves and port-scans whatever it finds. Use .test or RFC1918
#      literals only.
#   3. Every resource that can be encrypted, is - with a customer-managed key
#      where the service supports one.
#   4. No wildcard principals and no wildcard actions in any policy.
#   5. If a scanner reports anything against this workspace, the default
#      assumption is that the SCANNER regressed, not that this file is wrong.
#      Check that first.

locals {
  name = "tf-tests-hardened"
}

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# a CMK that everything else here uses
# ---------------------------------------------------------------------------

# A KMS key policy is the one place where `Resource = "*"` is not a wildcard
# in the usual sense: inside a key policy it means "this key", and there is no
# narrower form to write. Likewise, a key with no root-admin statement is
# unmanageable - AWS's own guidance requires one, or the key can never be
# re-policied and is effectively bricked.
#
# checkov reads the document in isolation, cannot tell it is a key policy, and
# so reports three findings against the recommended practice. The skips are
# the deliberate, reviewed answer rather than contorting the policy: this
# workspace's contract is zero findings, and a skip with a reason keeps that
# contract honest where a silent exception would not.
#
# `kms:*` is kept deliberately, and this is not laziness. Enumerating the admin
# actions instead - Create*/Describe*/Put*/Update*/Delete* and the rest - was
# tried here and KMS REFUSES the key outright:
#
#   MalformedPolicyDocumentException: The new key policy will not allow you to
#   update the key policy in the future.
#
# KMS runs a policy-lockout safety check on PutKeyPolicy and will not accept a
# key policy it cannot see a future administrator in, and it does not credit a
# `kms:Put*` prefix as covering PutKeyPolicy. So the narrowed form does not
# produce a tighter key, it produces no key at all. checkov's finding is not
# actionable, which is exactly why the skips below are skips.
data "aws_iam_policy_document" "cmk" {
  # checkov:skip=CKV_AWS_111:Key policies cannot scope Resource below "*"; it denotes the key itself.
  # checkov:skip=CKV_AWS_109:Root key administration is required or the key becomes unmanageable.
  # checkov:skip=CKV_AWS_356:As CKV_AWS_111 - "*" is the only valid Resource in a key policy.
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
}

resource "aws_kms_key" "main" {
  description             = "tf-tests hardened baseline"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.cmk.json

  tags = { Name = local.name }
}

resource "aws_kms_alias" "main" {
  name          = "alias/${local.name}"
  target_key_id = aws_kms_key.main.key_id
}

# ---------------------------------------------------------------------------
# bucket: private, encrypted with the CMK, versioned, logged, lifecycled
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "logs" {
  bucket = "${local.name}-logs"
}

resource "aws_s3_bucket_public_access_block" "logs" {
  bucket = aws_s3_bucket.logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.main.arn
    }

    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "logs" {
  bucket = aws_s3_bucket.logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

# The log bucket logs to itself under a separate prefix. Someone always asks
# why: a log bucket with no access logging at all is a real finding
# (tfsec AVD-AWS-0089), and pointing it at a second bucket only moves the
# question along by one. Self-logging under a distinct prefix terminates the
# chain, which is what AWS's own guidance does.
resource "aws_s3_bucket_logging" "logs" {
  bucket = aws_s3_bucket.logs.id

  target_bucket = aws_s3_bucket.logs.id
  target_prefix = "self-access/"
}

resource "aws_s3_bucket" "data" {
  bucket = "${local.name}-data"
}

resource "aws_s3_bucket_public_access_block" "data" {
  bucket = aws_s3_bucket.data.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.main.arn
    }

    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Access logging into the dedicated log bucket - one of the checks the
# insecure fixture deliberately fails.
resource "aws_s3_bucket_logging" "data" {
  bucket = aws_s3_bucket.data.id

  target_bucket = aws_s3_bucket.logs.id
  target_prefix = "s3-access/"
}

resource "aws_s3_bucket_lifecycle_configuration" "data" {
  bucket = aws_s3_bucket.data.id

  rule {
    id     = "expire-noncurrent"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# TLS-only, and no wildcard principal without a matching Deny semantic. This
# is a Deny statement, where Principal "*" is the correct and intended form -
# it denies everyone who does not meet the condition, rather than allowing
# everyone.
data "aws_iam_policy_document" "data" {
  statement {
    sid    = "DenyInsecureTransport"
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.data.arn,
      "${aws_s3_bucket.data.arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "data" {
  bucket = aws_s3_bucket.data.id
  policy = data.aws_iam_policy_document.data.json

  depends_on = [aws_s3_bucket_public_access_block.data]
}

# ---------------------------------------------------------------------------
# security group: no 0.0.0.0/0 ingress, every rule described
# ---------------------------------------------------------------------------

resource "aws_vpc" "main" {
  cidr_block           = "10.30.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = local.name }
}

resource "aws_cloudwatch_log_group" "flow_logs" {
  name              = "/${local.name}/vpc-flow-logs"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.main.arn
}

data "aws_iam_policy_document" "flow_logs_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["vpc-flow-logs.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "flow_logs" {
  name               = "${local.name}-flow-logs"
  assume_role_policy = data.aws_iam_policy_document.flow_logs_assume.json
}

# A log-group ARN must carry a ":*" suffix to cover the log STREAMS inside it -
# streams are created at runtime and cannot be enumerated ahead of time, so
# there is no narrower resource to name. tfsec sees the suffix, cannot resolve
# the ARN, and reports a wildcard on a sensitive action. Scoped as tightly as
# the API allows; the ignore records why it cannot go further.
#
# tfsec:ignore:aws-iam-no-policy-wildcards
data "aws_iam_policy_document" "flow_logs" {
  statement {
    sid    = "WriteFlowLogs"
    effect = "Allow"

    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogStreams",
    ]

    resources = ["${aws_cloudwatch_log_group.flow_logs.arn}:*"]
  }
}

resource "aws_iam_role_policy" "flow_logs" {
  name   = "${local.name}-flow-logs"
  role   = aws_iam_role.flow_logs.id
  policy = data.aws_iam_policy_document.flow_logs.json
}

# Flow logs on by default. An unlogged VPC is a real finding
# (tfsec AVD-AWS-0178), not a nice-to-have.
resource "aws_flow_log" "main" {
  vpc_id          = aws_vpc.main.id
  traffic_type    = "ALL"
  iam_role_arn    = aws_iam_role.flow_logs.arn
  log_destination = aws_cloudwatch_log_group.flow_logs.arn

  tags = { Name = "${local.name}-flow-logs" }
}

resource "aws_security_group" "app" {
  name        = "${local.name}-app"
  description = "Application tier, intra-VPC only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTPS from within the VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.main.cidr_block]
  }

  egress {
    description = "HTTPS to AWS service endpoints"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.main.cidr_block]
  }

  tags = { Name = "${local.name}-app" }
}

# ---------------------------------------------------------------------------
# encrypted storage and messaging
# ---------------------------------------------------------------------------

resource "aws_ebs_volume" "data" {
  availability_zone = "eu-west-2a"
  size              = 20
  type              = "gp3"
  encrypted         = true
  kms_key_id        = aws_kms_key.main.arn

  tags = { Name = "${local.name}-data" }
}

resource "aws_dynamodb_table" "sessions" {
  name         = "${local.name}-sessions"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "session_id"

  attribute {
    name = "session_id"
    type = "S"
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.main.arn
  }

  point_in_time_recovery {
    enabled = true
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  tags = { Name = "${local.name}-sessions" }
}

resource "aws_sqs_queue" "dlq" {
  name                      = "${local.name}-dlq"
  kms_master_key_id         = aws_kms_key.main.arn
  message_retention_seconds = 1209600
}

resource "aws_sqs_queue" "jobs" {
  name                      = "${local.name}-jobs"
  kms_master_key_id         = aws_kms_key.main.arn
  message_retention_seconds = 345600

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 5
  })
}

# Scoped to this account's own principals, named actions only.
data "aws_iam_policy_document" "jobs" {
  statement {
    sid    = "AllowThisAccountSend"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }

    actions = [
      "sqs:SendMessage",
      "sqs:GetQueueAttributes",
    ]

    resources = [aws_sqs_queue.jobs.arn]
  }
}

resource "aws_sqs_queue_policy" "jobs" {
  queue_url = aws_sqs_queue.jobs.id
  policy    = data.aws_iam_policy_document.jobs.json
}

resource "aws_sns_topic" "alerts" {
  name              = "${local.name}-alerts"
  kms_master_key_id = aws_kms_key.main.arn
}

# ---------------------------------------------------------------------------
# IAM: named actions, scoped resources, no wildcards
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "worker" {
  statement {
    sid    = "ReadData"
    effect = "Allow"

    actions = [
      "s3:GetObject",
      "s3:ListBucket",
    ]

    resources = [
      aws_s3_bucket.data.arn,
      "${aws_s3_bucket.data.arn}/*",
    ]
  }

  statement {
    sid    = "ConsumeJobs"
    effect = "Allow"

    actions = [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
    ]

    resources = [aws_sqs_queue.jobs.arn]
  }

  statement {
    sid    = "UseTheKey"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey",
    ]

    resources = [aws_kms_key.main.arn]
  }
}

resource "aws_iam_policy" "worker" {
  name        = "${local.name}-worker"
  description = "Least-privilege worker policy"
  policy      = data.aws_iam_policy_document.worker.json
}

# ---------------------------------------------------------------------------
# logging with a finite retention and a CMK
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_log_group" "app" {
  name = "/${local.name}/app"
  # 365 rather than a shorter window: checkov CKV_AWS_338 wants at least a
  # year, and this workspace is required to come back clean.
  retention_in_days = 365
  kms_key_id        = aws_kms_key.main.arn
}

# ---------------------------------------------------------------------------
# outputs - no secrets, nothing marked sensitive because nothing is
# ---------------------------------------------------------------------------

output "kms_key_arn" {
  description = "The CMK everything here is encrypted with."
  value       = aws_kms_key.main.arn
}

output "data_bucket_name" {
  description = "Private, CMK-encrypted, versioned, access-logged bucket."
  value       = aws_s3_bucket.data.bucket
}

output "jobs_queue_url" {
  description = "Encrypted work queue with a redrive policy."
  value       = aws_sqs_queue.jobs.url
}
