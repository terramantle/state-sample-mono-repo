# tf-tests

OpenTofu fixtures that exercise Terramantle end to end: the HTTP state
backend, state scanning, provider discovery and the private module registry.
The AWS side runs against LocalStack, so nothing here touches a real account.

One folder per workspace. Each folder is an independent OpenTofu root module
with its own backend address, its own state and its own lockfile — so they can
be applied in any order, in parallel, or individually.

```text
tf-tests/
  docker-compose.yml        one LocalStack container, shared by every workspace
  .env                      LOCALSTACK_AUTH_TOKEN + TF_HTTP_PASSWORD (gitignored)
  .env.example              copy this to .env

  network/                  VPC, subnets, SGs, private Route53, ACM
  serverless-api/           API Gateway -> Lambda -> DynamoDB
  event-pipeline/           SNS fan-out, EventBridge, Kinesis -> Firehose -> S3
  data-platform/            CMKs, encrypted buckets, Secrets Manager, SSM
  hardened-baseline/        NEGATIVE control - must report zero findings
  insecure-legacy/          POSITIVE control - deliberately insecure
  scanner-edge-cases/       state shapes the scanner has no test for
```

## Quick start

```bash
cp .env.example .env            # fill in LOCALSTACK_AUTH_TOKEN (optional)
docker compose up -d            # wait for the healthcheck to go green

export TF_HTTP_PASSWORD=...     # terramantle-bot token with state write
cd serverless-api
tofu init && tofu apply
```

Tear the fake account down with `docker compose down -v`. State lives in
Terramantle, not in the container, so destroying the container does not destroy
the recorded state versions.

## Credentials

Two different credentials, for two different things:

| Variable | Needed for | Without it |
| --- | --- | --- |
| `TF_HTTP_PASSWORD` | the HTTP state backend | `tofu init` fails — every workspace uses the remote backend |
| `LOCALSTACK_AUTH_TOKEN` | the hosted resource browser | everything still works; you just get no web UI |

`TF_HTTP_PASSWORD` is a `terramantle-bot` token with state write on the
`acme-demo` org. The backend username is hardcoded (`terramantle-bot`); only
the password comes from the environment.

Two workspaces additionally need credentials for Terramantle's **own** registry,
because they deliberately consume it:

- `insecure-legacy` — the `acme-demo/tls-keypair/tls` module, and the
  `random`/`tls` providers from `acme-demo.registry.terramantle.dev`
- nothing else; the other five resolve everything from
  `registry.opentofu.org`

Without those credentials `tofu init` in `insecure-legacy` fails with
`host acme-demo.registry.terramantle.dev requires authentication credentials`.
The other six workspaces init offline. That split is deliberate: the
org-registry dependency is confined to the one workspace whose purpose includes
exercising it.

## What LocalStack will and will not emulate

**The `SERVICES` list in `docker-compose.yml` is a strict allowlist.** Since
LocalStack 3, a service absent from it is refused at call time. Add a service
there before using it in a workspace.

**A list call is not a test.** `describe-db-instances`, `get-rest-apis` and
friends answer `200` with an empty list even for a disabled or unlicensed
service. Only a **write** proves a service is actually available. This is the
single easiest way to convince yourself something works when it does not.

**The auth token is a `freemium` licence, and that is not the same as Pro.**
The container reports `"edition": "pro"` in `/_localstack/info`, which is
misleading — it is the Pro *image* running under a freemium *licence*. Pro
services refuse with:

```text
Sorry, the <svc> service is not included within your LocalStack license,
but is available in an upgraded license.
```

Verified **unavailable** on this licence: RDS (and so DocumentDB and Neptune,
which route through it), ECS, EKS, ELB/ELBv2, CloudFront, Cognito, EFS,
AppSync, Athena, Glue, ElastiCache, Batch, Backup, CloudTrail, Organizations,
X-Ray, Transfer, SageMaker, MQ, DMS, MemoryDB, Timestream, Amplify, IoT,
Config.

Verified **available** (all confirmed by a real write): S3, EC2, IAM, STS, SSM,
CloudWatch Logs, CloudWatch, DynamoDB, DynamoDB Streams, SQS, SNS, KMS,
Secrets Manager, ACM, Lambda, API Gateway (v1 and v2), Route53, EventBridge,
EventBridge Scheduler, Kinesis, Firehose, Step Functions, CloudFormation,
Resource Groups, OpenSearch, Redshift, SES.

That is why there is no RDS anywhere in these fixtures even though an
unencrypted public database is the obvious scanner bait — it cannot be applied.
`insecure-legacy` uses DynamoDB, SQS and EBS to carry the same class of
finding.

**Lambda needs the Docker socket.** `docker-compose.yml` mounts
`/var/run/docker.sock` because LocalStack runs each function in a sibling
container. Without it, `aws_lambda_function` creation fails with
`InternalError: Error while creating lambda: Docker not available`.

## Why the hostnames look fake

Every hostname in these fixtures is under `.test` (RFC 6761 — guaranteed never
to resolve) or is an RFC1918 literal. That is a safety constraint, not a
stylistic one.

The state scanner's endpoint discovery walks every string in every resource
attribute, extracts anything shaped like a URL or hostname, **DNS-resolves it,
and port-scans whatever answers**. Its private-address check tests for an IPv4
*literal* only — so a hostname never counts as private, however internal it
looks. `db.internal.corp` would be resolved and scanned; `10.44.0.9` would not.

The original fixture embedded a real Slack webhook URL in an EC2 instance's
`user_data`, which put `hooks.slack.com` into state. That pointed
Terramantle's port scanner at Slack's production edge on every scan. The
literal is still in `insecure-legacy` as source-scanner bait, but it is no
longer referenced by any resource, so it never reaches state.

When adding a fixture: a resolvable hostname in a resource attribute means
Terramantle will scan that host. Use `.test`, `.invalid`, or an RFC1918
literal.

One unavoidable exception: LocalStack generates its own endpoint URLs, such as
`sqs.eu-west-2.localhost.localstack.cloud`, and those resolve to `127.0.0.1`.
They land in state and will be scanned, harmlessly, against the scanner pod's
own loopback.

## What each fixture is for

### `network/`

A three-tier VPC: public/private/data subnets across two AZs, per-tier route
tables, security groups that reference each other rather than CIDR blocks, a
private Route53 zone and a wildcard ACM certificate. Drives `for_each` over a
flattened two-dimensional map, so it produces many instances of few resource
addresses.

### `serverless-api/`

API Gateway (REST) in front of a Lambda, over an encrypted DynamoDB table,
with a least-privilege execution role. The handler is built from a heredoc via
`archive_file` so the fixture stays reviewable in a diff. Verified working end
to end: `POST /items` then `GET /items/{id}` returns the stored row.

Note the two-tier `aws_api_gateway_resource` split. A single `for_each`
resource whose `parent_id` looks itself up in the same block is a dependency
**cycle** to OpenTofu — it builds the graph per resource block, not per
instance. Keep the tiers separate.

### `event-pipeline/`

SNS fan-out to three SQS consumers, each with its own DLQ and redrive policy
and a queue policy scoped by `aws:SourceArn` rather than `Principal: "*"`;
an EventBridge custom bus with a pattern-matched rule; an EventBridge
Scheduler schedule with a confused-deputy guard on its role; and a Kinesis
stream feeding a Firehose that writes Hive-partitioned GZIP to S3. Verified:
publishing to the topic delivers to all three queues.

### `data-platform/`

A customer-managed KMS key per data domain with rotation and an explicit key
policy, buckets encrypted with those CMKs (plus a bucket policy that *denies*
writes not using the right key), generated credentials in Secrets Manager,
and SSM parameters that are `SecureString` with the CMK named.

This workspace deliberately puts **real generated secret material** into
state — that is inherent to Terraform-managed secrets, not a mistake. It is
useful precisely because those are high-entropy generated values, where
`insecure-legacy`'s are hardcoded literals. A secret scanner that cannot tell
the two apart is not much use.

### `hardened-baseline/` — the negative control

Exists to produce **zero findings**. Every other fixture is bait of some kind,
which meant a false-positive regression in the scanners had nothing to show up
against. Verified clean: tfsec 0 at every severity, checkov 0 failed, trivy 0
secrets in state, trufflehog 0.

The file carries its own editing rules. The important one: **if a scanner
reports something here, assume the scanner regressed before assuming the
fixture is wrong.**

Two findings in it are suppressed with documented reasons rather than
"fixed", because the fix is worse than the finding:

- The KMS key policy keeps `kms:*` for the account root. Enumerating the admin
  actions instead was tried, and KMS **refuses the key**:
  `MalformedPolicyDocumentException: The new key policy will not allow you to
  update the key policy in the future.` Its lockout safety check does not
  credit `kms:Put*` as covering `PutKeyPolicy`, so the narrower policy yields
  no key at all. checkov's three findings there are not actionable.
- A log-group ARN must carry a `:*` suffix to cover the streams inside it,
  which are created at runtime and cannot be enumerated. tfsec reads the
  suffix as a wildcard on a sensitive action.

### `insecure-legacy/` — the positive control

The original single-file fixture, carried over intact. Deliberately trips
everything: public ACL, wildcard bucket and queue policies, 0.0.0.0/0 on 22
and 3389, unencrypted DynamoDB/SQS/SNS/EBS, IMDSv1, admin wildcard IAM,
infinite log retention, plaintext SSM, a 1024-bit RSA key, and dead
credentials in several shapes. Currently: 32 tfsec findings (5 critical, 16
high), 36 checkov failures, 5 trufflehog detections.

It also carries the **state churn** resources: `timestamp()` feeds a
`random_uuid` keeper, so every apply writes a new state serial even when
nothing else moved. That is what makes it useful for exercising the backend's
lock/upload/version/scan cycle.

**This workspace will block a commit.** See "Committing" below.

### `scanner-edge-cases/`

Not a realistic application — the smallest set of resources that produces
state shapes the scanner's extraction code handles but has no fixture for.
Each is verified present in the applied state:

| Shape | Why it matters |
| --- | --- |
| `for_each` with string keys (`acme.co`, `beta-corp`) | 3 instances of one address; the scanner's address builder omits the index, so findings on different instances collide |
| `aws_sqs_queue.collision` at the root **and** in `module.nested` | the module path collapses in provider refs; two identical type/name pairs exercise the line index's moving cursor |
| two provider aliases (`.ireland`, `.frankfurt`), one crossing a module boundary | all three collapse to a single `{hashicorp, aws}` ref — the alias is discarded |
| a data source carrying a secret | data sources are **excluded** from provider extraction and resource counts but **included** in secret scanning — verified: the token lives only in `data.aws_iam_policy_document.with_secret` and both trivy and trufflehog find it |
| hostnames nested in arrays-of-objects | endpoint discovery's recursive walk, which has no test file at all |
| RFC1918 literal next to a `.test` hostname | pins that the private check is IPv4-literal-only |

## Workspace naming

Backend addresses are `/state/acme-demo/tf-tests-<folder>`. Keep them **flat** —
the protocol router accepts slashes, but the management API and the portal
treat a workspace as a single path segment, so `team/env/prod` would not
address cleanly from the UI.

The first `LOCK` or `POST` against a new path **silently creates** a
`state_workspaces` row. Seven folders means seven rows; renaming a folder
without renaming its backend address leaves an orphan.

Constraints: `[a-zA-Z0-9._-]`, non-empty, no `..`, must not end in `.lock`
(reserved — the backend strips that suffix to find the lock), 255 characters
max.

## Committing

`insecure-legacy/` contains deliberate secret literals, and the repo's
pre-commit hook (`scripts/trufflehog-staged.sh`) scans every staged file and
blocks on **any** result class — verified, unverified and unknown. It has no
exclude mechanism, so staging that workspace blocks the commit on 5 findings.

This directory was untracked before the refactor, so the problem never arose.

`scanner-edge-cases` needs a secret in **state** too, and avoids the problem
rather than inheriting it: it assembles a PAT-shaped value at apply time from a
prefix plus a `random_string`, so nothing in the source matches
`ghp_[0-9a-zA-Z]{36}` while the value in state does. Verified — the only
workspace that trips the hook is `insecure-legacy`, and only because hardcoded
literals are the entire point of it. If you add a fixture that needs a secret,
do it the `scanner-edge-cases` way.

For `insecure-legacy`, pick one deliberately:

1. **Exclude the fixture in the hook** — the honest fix, but it widens a hole
   in a security control, so it should be a reviewed change with the path
   pinned narrowly rather than a glob.
2. **`SKIP=trufflehog git commit`** — works, and teaches the habit of skipping
   the secret scanner. Not recommended as the standing answer.
3. **Keep `insecure-legacy/` untracked** — commit the other six. Loses the
   positive control from version control, which is most of its value.

Nothing here picks for you. The other six workspaces commit cleanly.

## Running the scanners locally

The same tools the scanner pod uses:

```bash
# source scanners, against the HCL

tfsec . --no-colour --soft-fail
checkov -d . --quiet --compact --framework terraform

# secret scanners, against STATE
# (pretty-print first: the scanner re-serialises state before line-based
#  tools run, so a minified file would collapse to "line 1")

python3 -c "import json;d=json.load(open('terraform.tfstate'));print(json.dumps(d,indent=2))" > /tmp/state.json
trivy fs --scanners secret /tmp/state.json
trufflehog filesystem /tmp/state.json --no-update
```

## Gotchas worth knowing

- **`tofu init` needs the backend credential.** Every workspace uses the
  remote HTTP backend, so there is no offline path by default. To work without
  it, drop a local-state override in the folder and `tofu init -reconfigure`:

  ```bash
  printf 'terraform {\n  backend "local" {}\n}\n' > zz_local_override.tf
  tofu init -reconfigure && tofu apply
  rm zz_local_override.tf        # before committing
  ```

  The filename **must** end in `_override.tf`. OpenTofu only merges override
  semantics for that suffix; any other name is just a second `terraform` block
  and fails with `Duplicate backend configuration`. The `.gitignore` covers
  `*.tfstate`, so a stray local state will not be committed, but the override
  file itself is not ignored — remove it.
- **The `invoke_url` output in `serverless-api` is an AWS-shaped URL**
  (`<id>.execute-api.eu-west-2.amazonaws.com`) and will not work locally. Call
  LocalStack directly instead:
  `http://localhost:4566/restapis/<id>/<stage>/_user_request_/items`.
- **Provider versions are pinned to `aws ~> 5.0` everywhere.**
  `insecure-legacy` requires 5.x specifically: the deprecated
  `aws_s3_bucket.acl` argument it uses as bait was removed in 6.x. Keeping the
  pin uniform means one lockfile idiom across all seven.
- **ACM certificates are not validated.** There is no
  `aws_acm_certificate_validation` in `network/` because against a real
  account it would block the apply on a DNS challenge.
