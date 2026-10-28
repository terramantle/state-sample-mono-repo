# tf-tests-event-pipeline - fan-out messaging plus a streaming archive.
#
# Two independent paths that a real event-driven system usually has both of:
#
#   SNS topic ---> SQS queues (fan-out, each with its own DLQ)
#   EventBridge --> SQS (scheduled + rule-matched events)
#   Kinesis stream --> Firehose --> S3 (raw archive, partitioned)
#
# Everything is encrypted with AWS-managed keys and every queue policy names a
# single principal condition rather than "*". The wide-open counterparts are in
# ../insecure-legacy.

locals {
  name = "tf-tests-events"

  # Fan-out consumers. Each gets a main queue and a redrive target.
  consumers = {
    indexer  = { visibility = 60, max_receives = 5 }
    notifier = { visibility = 30, max_receives = 3 }
    auditor  = { visibility = 120, max_receives = 10 }
  }
}

data "aws_caller_identity" "current" {}

# ---------------------------------------------------------------------------
# fan-out: SNS -> SQS
# ---------------------------------------------------------------------------

resource "aws_sns_topic" "events" {
  name = "${local.name}-events"

  # AWS-managed SNS key. A customer-managed CMK would be better still; the
  # point here is that it is not unencrypted.
  kms_master_key_id = "alias/aws/sns"
}

resource "aws_sqs_queue" "dlq" {
  for_each = local.consumers

  name                      = "${local.name}-${each.key}-dlq"
  message_retention_seconds = 1209600 # 14 days, the maximum
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "consumer" {
  for_each = local.consumers

  name                       = "${local.name}-${each.key}"
  visibility_timeout_seconds = each.value.visibility
  message_retention_seconds  = 345600 # 4 days
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq[each.key].arn
    maxReceiveCount     = each.value.max_receives
  })
}

# Allow the topic to deliver, and nothing else. Principal is the SNS service
# narrowed by SourceArn to this one topic - not Principal "*".
data "aws_iam_policy_document" "consumer" {
  for_each = local.consumers

  statement {
    sid    = "AllowThisTopicOnly"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.consumer[each.key].arn]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_sns_topic.events.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "consumer" {
  for_each = local.consumers

  queue_url = aws_sqs_queue.consumer[each.key].id
  policy    = data.aws_iam_policy_document.consumer[each.key].json
}

resource "aws_sns_topic_subscription" "consumer" {
  for_each = local.consumers

  topic_arn = aws_sns_topic.events.arn
  protocol  = "sqs"
  endpoint  = aws_sqs_queue.consumer[each.key].arn

  # Deliver the SNS envelope's payload directly, so consumers do not have to
  # unwrap it.
  raw_message_delivery = true
}

# ---------------------------------------------------------------------------
# EventBridge: a rule on a custom bus, plus a schedule
# ---------------------------------------------------------------------------

resource "aws_cloudwatch_event_bus" "main" {
  name = local.name
}

resource "aws_cloudwatch_event_rule" "order_placed" {
  name           = "${local.name}-order-placed"
  event_bus_name = aws_cloudwatch_event_bus.main.name
  description    = "Route order.placed events to the indexer queue"

  event_pattern = jsonencode({
    source        = ["tf-tests.orders"]
    "detail-type" = ["order.placed"]
    detail = {
      total = [{ numeric = [">", 0] }]
    }
  })
}

resource "aws_cloudwatch_event_target" "order_placed" {
  rule           = aws_cloudwatch_event_rule.order_placed.name
  event_bus_name = aws_cloudwatch_event_bus.main.name
  target_id      = "indexer"
  arn            = aws_sqs_queue.consumer["indexer"].arn
}

# A periodic sweep, the EventBridge Scheduler flavour rather than a cron rule.
resource "aws_scheduler_schedule" "nightly_audit" {
  name                         = "${local.name}-nightly-audit"
  schedule_expression          = "cron(15 2 * * ? *)"
  schedule_expression_timezone = "Europe/London"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_sqs_queue.consumer["auditor"].arn
    role_arn = aws_iam_role.scheduler.arn

    input = jsonencode({
      job = "nightly-audit"
    })
  }
}

data "aws_iam_policy_document" "scheduler_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }

    # Confused-deputy guard: only this account's schedules may assume it.
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "${local.name}-scheduler"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume.json
}

resource "aws_iam_role_policy" "scheduler" {
  name = "${local.name}-scheduler"
  role = aws_iam_role.scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["sqs:SendMessage"]
      Resource = [aws_sqs_queue.consumer["auditor"].arn]
    }]
  })
}

# ---------------------------------------------------------------------------
# streaming archive: Kinesis -> Firehose -> S3
# ---------------------------------------------------------------------------

resource "aws_kinesis_stream" "ingest" {
  name             = "${local.name}-ingest"
  retention_period = 24

  stream_mode_details {
    stream_mode = "ON_DEMAND"
  }

  encryption_type = "KMS"
  kms_key_id      = "alias/aws/kinesis"
}

resource "aws_s3_bucket" "archive" {
  bucket = "${local.name}-archive"
}

resource "aws_s3_bucket_public_access_block" "archive" {
  bucket = aws_s3_bucket.archive.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "archive" {
  bucket = aws_s3_bucket.archive.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "archive" {
  bucket = aws_s3_bucket.archive.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "archive" {
  bucket = aws_s3_bucket.archive.id

  rule {
    id     = "expire-raw"
    status = "Enabled"

    filter {
      prefix = "raw/"
    }

    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }

    expiration {
      days = 365
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
}

data "aws_iam_policy_document" "firehose_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["firehose.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "firehose" {
  name               = "${local.name}-firehose"
  assume_role_policy = data.aws_iam_policy_document.firehose_assume.json
}

resource "aws_iam_role_policy" "firehose" {
  name = "${local.name}-firehose"
  role = aws_iam_role.firehose.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:AbortMultipartUpload",
          "s3:GetBucketLocation",
          "s3:GetObject",
          "s3:ListBucket",
          "s3:ListBucketMultipartUploads",
          "s3:PutObject",
        ]
        Resource = [
          aws_s3_bucket.archive.arn,
          "${aws_s3_bucket.archive.arn}/*",
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "kinesis:DescribeStream",
          "kinesis:GetShardIterator",
          "kinesis:GetRecords",
          "kinesis:ListShards",
        ]
        Resource = [aws_kinesis_stream.ingest.arn]
      },
    ]
  })
}

resource "aws_kinesis_firehose_delivery_stream" "archive" {
  name        = "${local.name}-archive"
  destination = "extended_s3"

  kinesis_source_configuration {
    kinesis_stream_arn = aws_kinesis_stream.ingest.arn
    role_arn           = aws_iam_role.firehose.arn
  }

  extended_s3_configuration {
    role_arn   = aws_iam_role.firehose.arn
    bucket_arn = aws_s3_bucket.archive.arn

    # Hive-style partitioning, so the archive is queryable by date.
    prefix              = "raw/dt=!{timestamp:yyyy-MM-dd}/"
    error_output_prefix = "errors/dt=!{timestamp:yyyy-MM-dd}/!{firehose:error-output-type}/"

    buffering_size     = 5
    buffering_interval = 300
    compression_format = "GZIP"
  }

  depends_on = [aws_iam_role_policy.firehose]
}

# ---------------------------------------------------------------------------
# outputs
# ---------------------------------------------------------------------------

output "topic_arn" {
  description = "Fan-out SNS topic."
  value       = aws_sns_topic.events.arn
}

output "consumer_queue_urls" {
  description = "Queue URL per consumer."
  value       = { for k, q in aws_sqs_queue.consumer : k => q.url }
}

output "event_bus_name" {
  description = "Custom EventBridge bus."
  value       = aws_cloudwatch_event_bus.main.name
}

output "ingest_stream_name" {
  description = "Kinesis stream feeding the Firehose archive."
  value       = aws_kinesis_stream.ingest.name
}
