# tf-tests-scanner-edge-cases - shapes the state scanner has no test for.
#
# This workspace is not a realistic application. It is the smallest set of
# resources that produces the STATE SHAPES the scanner's extraction code has to
# handle and currently has no fixture for. Each section says which code path it
# targets and what the expected behaviour is, so that a change in behaviour is
# a visible diff rather than a mystery.
#
# Paths targeted here (all in
# packages/scanner-runtime/scanners/state/src and
# packages/scanner-runtime/src/tools/stateResourceResolver.ts):
#
#   1. for_each with STRING keys       -> instance addresses collide in findings
#   2. module-nested resources         -> module path collapses in provider refs
#   3. provider ALIASES                -> alias discarded (see providers.tf)
#   4. data sources carrying secrets   -> ignored for providers, SCANNED for findings
#   5. nested + array-of-object attrs  -> endpoint discovery's recursive walk
#   6. duplicate type/name across module boundaries -> line-index cursor
#
# Nothing here is hardened; nothing here is bait for its own sake either.

locals {
  # Keys chosen to be awkward on purpose: a dot, a hyphen and a slash-free
  # path-ish string. These become the instance index_key in state, which the
  # scanner's address builder does NOT include - so two instances of the same
  # resource produce the same `resource` string on a finding.
  tenants = {
    "acme.co"   = { region = "eu-west-2", tier = "gold" }
    "beta-corp" = { region = "eu-west-1", tier = "silver" }
    "gamma_io"  = { region = "eu-central-1", tier = "bronze" }
  }
}

# ---------------------------------------------------------------------------
# 1. for_each with string keys
#
# Expectation: three instances of ONE resource address. classifyResources
# counts instances (3), not blocks (1). Findings resolved against any of them
# report the same `aws_ssm_parameter.tenant_dsn` address with no index.
# ---------------------------------------------------------------------------

resource "aws_ssm_parameter" "tenant_dsn" {
  for_each = local.tenants

  name = "/edge-cases/${each.key}/dsn"
  type = "String"

  # A different fake credential per instance, so a secret scanner has
  # something distinct to find in each and the address collision is
  # observable rather than theoretical. Host is .test - unresolvable.
  value = "postgres://${each.key}:pw-${each.value.tier}-8f2a1c@db.${each.value.tier}.internal.test:5432/app"
}

# ---------------------------------------------------------------------------
# 2 + 6. module-nested resources, with a type/name pair that also exists at
# the root.
#
# Expectation: `aws_sqs_queue.collision` exists BOTH at the root and inside
# module.nested. Provider refs from both collapse to one {hashicorp, aws}.
# The line index anchors by a `"type": ... "name": ...` regex with a moving
# cursor, so two identical type/name pairs in the same state file exercise
# the cursor rather than the simple first-match case.
# ---------------------------------------------------------------------------

resource "aws_sqs_queue" "collision" {
  name = "edge-cases-collision-root"
}

module "nested" {
  source = "./modules/queue"

  queue_name = "edge-cases-collision-child"
}

# A module that uses an ALIASED provider, so the alias crosses a module
# boundary in state.
module "replica" {
  source = "./modules/queue"

  queue_name = "edge-cases-replica"

  providers = {
    aws = aws.ireland
  }
}

# ---------------------------------------------------------------------------
# 3. provider aliases at the root (see providers.tf for the declarations)
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "ireland" {
  provider = aws.ireland
  bucket   = "edge-cases-ireland"
}

resource "aws_s3_bucket" "frankfurt" {
  provider = aws.frankfurt
  bucket   = "edge-cases-frankfurt"
}

# ---------------------------------------------------------------------------
# 4. a DATA source whose attributes carry secret-shaped material.
#
# Expectation, and the asymmetry worth pinning: data sources are EXCLUDED from
# provider extraction and from the real/internal resource split, but they are
# INCLUDED in secret scanning and endpoint discovery - trivy and trufflehog
# scan the state as text, and the endpoint walker iterates every resource
# regardless of mode. So a secret that only ever appears in a data source
# should still be reported, and should NOT change the resource counts.
# ---------------------------------------------------------------------------

resource "random_string" "fake_pat" {
  length  = 36
  special = false
  upper   = true
  lower   = true
  numeric = true

  # Stable across applies so the value in state does not churn every run -
  # this workspace is about state SHAPE, not state churn. The churning
  # fixture is ../insecure-legacy.
  keepers = {
    fixture = "scanner-edge-cases"
  }
}

# The parameter above, read back. Its `value` lands in state under a data
# resource with mode = "data". Nothing reads it: being in state is the point.
# tflint-ignore: terraform_unused_declarations
data "aws_ssm_parameter" "leaked_dsn" {
  name = aws_ssm_parameter.tenant_dsn["acme.co"].name

  depends_on = [aws_ssm_parameter.tenant_dsn]
}

# A policy document rendered into state, carrying a dead credential in a
# condition value - secret-shaped text inside a data source's JSON attribute.
# Nothing reads it either.
# tflint-ignore: terraform_unused_declarations
data "aws_iam_policy_document" "with_secret" {
  statement {
    sid       = "AllowWithToken"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.collision.arn]

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      # GitHub-PAT-shaped, ASSEMBLED AT APPLY TIME rather than written as a
      # literal. The point of this fixture is a secret that reaches STATE
      # inside a data source - the source file does not need to contain one,
      # and if it did, the repo's pre-commit trufflehog hook would block the
      # commit (it scans every staged file and has no exclude mechanism).
      #
      # Split across a prefix and a random suffix, nothing in this file
      # matches `ghp_[0-9a-zA-Z]{36}`; the value in state does.
      values = ["ghp_${random_string.fake_pat.result}"]
    }
  }
}

# ---------------------------------------------------------------------------
# 5. nested objects and arrays-of-objects in instance attributes.
#
# Expectation: endpoint discovery walks objects AND arrays of objects
# recursively, pulling every string that parses as a URL or bare hostname. The
# lifecycle rules below bury hostnames two levels deep inside a list of
# objects, which is the shape the recursive walk exists for and has no test
# covering. All hosts are .test, so none resolve and none are port-scanned.
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "nested_attrs" {
  bucket = "edge-cases-nested-attrs"
}

resource "aws_s3_bucket_lifecycle_configuration" "nested_attrs" {
  bucket = aws_s3_bucket.nested_attrs.id

  rule {
    id     = "replicate-to-origin-a.edge.internal.test"
    status = "Enabled"

    filter {
      and {
        prefix = "from-origin-a.edge.internal.test/"

        tags = {
          upstream = "https://origin-a.edge.internal.test:8443/ingest"
          fallback = "origin-b.edge.internal.test"
        }
      }
    }

    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
  }

  rule {
    id     = "second-rule"
    status = "Enabled"

    filter {
      and {
        prefix = "logs/"

        tags = {
          upstream = "http://collector.edge.internal.test:4318/v1/logs"
          peer     = "10.44.0.17"
        }
      }
    }

    expiration {
      days = 90
    }
  }
}

# An RFC1918 literal and an unresolvable hostname side by side, so the
# private-vs-public branch of isPrivateAddress is exercised in one resource.
# Note the asymmetry being pinned: isPrivateAddress tests an IPv4 LITERAL
# only, so "db.internal.test" is NOT classified private even though it is
# obviously internal - it is merely unresolvable, which is what keeps it safe.
resource "aws_sns_topic" "endpoints" {
  name = "edge-cases-endpoints"

  tags = {
    private_literal = "10.44.0.9"
    private_hostish = "db.internal.test"
    loopback        = "127.0.0.1"
    link_local      = "169.254.169.254"
  }
}

# ---------------------------------------------------------------------------
# outputs
# ---------------------------------------------------------------------------

output "tenant_parameter_names" {
  description = "Three instances of one resource address."
  value       = { for k, p in aws_ssm_parameter.tenant_dsn : k => p.name }
}

output "collision_queue_urls" {
  description = "Root and module-nested queue sharing a type/name pair."
  value = {
    root    = aws_sqs_queue.collision.url
    nested  = module.nested.queue_url
    replica = module.replica.queue_url
  }
}
