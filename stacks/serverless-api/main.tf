# tf-tests-serverless-api - a REST API over Lambda and DynamoDB.
#
# API Gateway (REST, v1) -> Lambda -> DynamoDB, with a least-privilege
# execution role and a log group with a finite retention. Routes are driven by
# for_each over a map, which is both idiomatic and a deliberate exercise of the
# scanner's instance-level counting: five routes become five instances of the
# same resource address.

locals {
  name = "tf-tests-api"

  # One entry per REST route. method_path is the API Gateway resource path.
  routes = {
    list_items  = { path = "items", method = "GET" }
    create_item = { path = "items", method = "POST" }
    get_item    = { path = "items/{id}", method = "GET" }
    update_item = { path = "items/{id}", method = "PUT" }
    delete_item = { path = "items/{id}", method = "DELETE" }
  }

  # API Gateway resources are declared as two explicit tiers rather than one
  # self-referencing for_each. A resource whose parent_id looks itself up in
  # the same block (aws_api_gateway_resource.part[...] inside
  # aws_api_gateway_resource.part) is a graph cycle to OpenTofu even when the
  # paths form a clean tree - it builds the dependency graph per resource
  # block, not per instance. Keep the tiers separate.
  collections = toset(["items"])

  members = {
    "items/{id}" = { parent = "items", path_part = "{id}" }
  }
}

# ---------------------------------------------------------------------------
# storage
# ---------------------------------------------------------------------------

resource "aws_dynamodb_table" "items" {
  name         = "${local.name}-items"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "pk"
  range_key    = "sk"

  attribute {
    name = "pk"
    type = "S"
  }

  attribute {
    name = "sk"
    type = "S"
  }

  # Encryption at rest and PITR both on - the unencrypted counterpart is in
  # ../insecure-legacy.
  server_side_encryption {
    enabled = true
  }

  point_in_time_recovery {
    enabled = true
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  tags = { Name = "${local.name}-items" }
}

# ---------------------------------------------------------------------------
# execution role - scoped to this one table and this one log group
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  name               = "${local.name}-exec"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "lambda_permissions" {
  statement {
    sid    = "TableAccess"
    effect = "Allow"

    # Named actions rather than dynamodb:* - no wildcards in this workspace.
    actions = [
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
      "dynamodb:DeleteItem",
      "dynamodb:Query",
    ]

    resources = [
      aws_dynamodb_table.items.arn,
      "${aws_dynamodb_table.items.arn}/index/*",
    ]
  }

  statement {
    sid    = "Logs"
    effect = "Allow"

    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]

    resources = ["${aws_cloudwatch_log_group.lambda.arn}:*"]
  }
}

resource "aws_iam_role_policy" "lambda" {
  name   = "${local.name}-policy"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda_permissions.json
}

# ---------------------------------------------------------------------------
# function
# ---------------------------------------------------------------------------

# The handler's source is the heredoc below, so it stays reviewable in a diff.
# The function itself reads the COMMITTED handler.zip, not this data source's
# output: a data source is read at plan time, on the machine that plans, and the
# pipeline applies the saved plan on another machine, where the zip it wrote
# does not exist ("reading ZIP file: no such file or directory").
#
# So this block now only rebuilds the zip for comparison. After changing the
# source, run `tofu plan`, copy .terraform/tmp/handler.zip over handler.zip and
# commit both; the check below says so when the two differ.
data "archive_file" "handler" {
  type        = "zip"
  output_path = "${path.module}/.terraform/tmp/handler.zip"

  source {
    filename = "index.mjs"
    content  = <<-EOT
      import {
        DynamoDBClient, GetItemCommand, PutItemCommand,
      } from '@aws-sdk/client-dynamodb'

      const db = new DynamoDBClient({})
      const TABLE = process.env.ITEMS_TABLE

      export const handler = async (event) => {
        const method = event.httpMethod ?? 'GET'
        const id = event.pathParameters?.id

        if (method === 'GET' && id) {
          const out = await db.send(new GetItemCommand({
            TableName: TABLE,
            Key: { pk: { S: `item#$${id}` }, sk: { S: 'v0' } },
          }))
          return {
            statusCode: out.Item ? 200 : 404,
            body: JSON.stringify(out.Item ?? { error: 'not_found' }),
          }
        }

        if (method === 'POST') {
          const body = JSON.parse(event.body ?? '{}')
          await db.send(new PutItemCommand({
            TableName: TABLE,
            Item: {
              pk: { S: `item#$${body.id}` },
              sk: { S: 'v0' },
              name: { S: String(body.name ?? '') },
            },
          }))
          return { statusCode: 201, body: '{"ok":true}' }
        }

        return { statusCode: 405, body: '{"error":"method_not_allowed"}' }
      }
    EOT
  }
}

check "handler_zip_is_current" {
  assert {
    condition     = data.archive_file.handler.output_base64sha256 == filebase64sha256("${path.module}/handler.zip")
    error_message = "handler.zip was not built from the source in main.tf: copy .terraform/tmp/handler.zip over it and commit."
  }
}

# Created before the function so the function does not race it into existence
# with an infinite retention.
resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${local.name}"
  retention_in_days = 14
}

resource "aws_lambda_function" "api" {
  function_name = local.name
  role          = aws_iam_role.lambda.arn
  handler       = "index.handler"
  runtime       = "nodejs20.x"
  timeout       = 10
  memory_size   = 256

  filename         = "${path.module}/handler.zip"
  source_code_hash = filebase64sha256("${path.module}/handler.zip")

  environment {
    variables = {
      # Config only. Secrets belong in ../data-platform's Secrets Manager
      # entries, fetched at runtime - never in a Lambda env var, which is
      # readable by anyone with lambda:GetFunctionConfiguration.
      ITEMS_TABLE = aws_dynamodb_table.items.name
      LOG_LEVEL   = "info"
    }
  }

  depends_on = [
    aws_iam_role_policy.lambda,
    aws_cloudwatch_log_group.lambda,
  ]
}

# ---------------------------------------------------------------------------
# API Gateway
# ---------------------------------------------------------------------------

resource "aws_api_gateway_rest_api" "api" {
  name        = local.name
  description = "tf-tests serverless API fixture"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

# Tier 1: collections hanging off the API root.
resource "aws_api_gateway_resource" "collection" {
  for_each = local.collections

  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_rest_api.api.root_resource_id
  path_part   = each.value
}

# Tier 2: members nested under a collection.
resource "aws_api_gateway_resource" "member" {
  for_each = local.members

  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.collection[each.value.parent].id
  path_part   = each.value.path_part
}

locals {
  # Flat path => resource id, so the method/integration blocks below do not
  # have to care which tier a route's path lives in.
  resource_ids = merge(
    { for k, r in aws_api_gateway_resource.collection : k => r.id },
    { for k, r in aws_api_gateway_resource.member : k => r.id },
  )
}

resource "aws_api_gateway_method" "route" {
  for_each = local.routes

  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = local.resource_ids[each.value.path]
  http_method   = each.value.method
  authorization = "NONE"

  request_parameters = (
    strcontains(each.value.path, "{id}")
    ? { "method.request.path.id" = true }
    : {}
  )
}

resource "aws_api_gateway_integration" "route" {
  for_each = local.routes

  rest_api_id = aws_api_gateway_rest_api.api.id
  resource_id = local.resource_ids[each.value.path]
  http_method = aws_api_gateway_method.route[each.key].http_method

  # Lambda proxy integration is always POST to the function's invoke ARN,
  # regardless of the method the client used.
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.api.invoke_arn
}

resource "aws_api_gateway_deployment" "api" {
  rest_api_id = aws_api_gateway_rest_api.api.id

  # Redeploy whenever any route changes. Hashing the route map is enough
  # because the integrations are derived from it.
  triggers = {
    redeploy = sha1(jsonencode(local.routes))
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [
    aws_api_gateway_integration.route,
  ]
}

resource "aws_api_gateway_stage" "dev" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  deployment_id = aws_api_gateway_deployment.api.id
  stage_name    = "dev"
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  principal     = "apigateway.amazonaws.com"

  # Scoped to this API, not to every API in the account.
  source_arn = "${aws_api_gateway_rest_api.api.execution_arn}/*/*"
}

# ---------------------------------------------------------------------------
# outputs
# ---------------------------------------------------------------------------

output "rest_api_id" {
  description = "API Gateway REST API id."
  value       = aws_api_gateway_rest_api.api.id
}

output "invoke_url" {
  description = "Stage invoke URL. Points at LocalStack, so it is a 127.0.0.1 URL in practice."
  value       = aws_api_gateway_stage.dev.invoke_url
}

output "items_table_name" {
  description = "DynamoDB table backing the API."
  value       = aws_dynamodb_table.items.name
}
