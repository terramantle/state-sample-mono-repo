# tf-tests-network - the platform networking baseline.
#
# A realistic three-tier VPC: public/private/data subnets across two AZs, an
# internet gateway, per-tier route tables, scoped security groups, a private
# Route53 zone and an ACM certificate.
#
# Hostnames here are deliberately under `.test` (RFC 6761, guaranteed never to
# resolve) and all A records point at RFC1918 literals. That is not cosmetic:
# the state scanner extracts every hostname from resource attributes, resolves
# it, and port-scans anything that is not a literal private IPv4. See
# ../README.md "Why the hostnames look fake".

locals {
  vpc_cidr = "10.20.0.0/16"

  # Two AZs, three tiers. Subnet CIDRs derived rather than hardcoded so the
  # shape stays obvious and non-overlapping.
  azs = ["eu-west-2a", "eu-west-2b"]

  tiers = {
    public  = { newbits = 8, netnum_base = 0, public = true }
    private = { newbits = 8, netnum_base = 10, public = false }
    data    = { newbits = 8, netnum_base = 20, public = false }
  }

  # Flattened {tier}-{az} => subnet spec, the idiomatic way to drive for_each
  # over two dimensions.
  subnets = merge([
    for tier, cfg in local.tiers : {
      for idx, az in local.azs :
      "${tier}-${idx}" => {
        tier      = tier
        az        = az
        cidr      = cidrsubnet(local.vpc_cidr, cfg.newbits, cfg.netnum_base + idx)
        is_public = cfg.public
      }
    }
  ]...)

  internal_zone = "platform.internal.test"
}

resource "aws_vpc" "main" {
  cidr_block           = local.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "tf-tests-network" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "tf-tests-network-igw" }
}

resource "aws_subnet" "tier" {
  for_each = local.subnets

  vpc_id            = aws_vpc.main.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az

  # Private and data tiers must never hand out public IPs.
  map_public_ip_on_launch = each.value.is_public

  tags = {
    Name = "tf-tests-${each.key}"
    Tier = each.value.tier
  }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "tf-tests-public" }
}

# Private and data tiers get a table with no default route at all - egress
# would be a NAT gateway in a real account, which LocalStack community does not
# usefully emulate, so the absence is deliberate rather than an oversight.
resource "aws_route_table" "internal" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "tf-tests-internal" }
}

resource "aws_route_table_association" "tier" {
  for_each = local.subnets

  subnet_id = aws_subnet.tier[each.key].id
  route_table_id = (
    each.value.is_public
    ? aws_route_table.public.id
    : aws_route_table.internal.id
  )
}

# ---------------------------------------------------------------------------
# security groups - scoped on purpose; the wide-open ones live in
# ../insecure-legacy.
# ---------------------------------------------------------------------------

resource "aws_security_group" "alb" {
  name        = "tf-tests-alb"
  description = "Public ingress on 443 only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTPS from the internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "To the application tier"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [local.vpc_cidr]
  }

  tags = { Name = "tf-tests-alb" }
}

resource "aws_security_group" "app" {
  name        = "tf-tests-app"
  description = "Application tier - ingress from the ALB SG only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "From the load balancer"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    description = "HTTPS to AWS APIs and upstreams"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "tf-tests-app" }
}

resource "aws_security_group" "data" {
  name        = "tf-tests-data"
  description = "Data tier - Postgres from the application tier only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "Postgres from the application tier"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.app.id]
  }

  # No egress rules at all: the data tier initiates nothing.

  tags = { Name = "tf-tests-data" }
}

# ---------------------------------------------------------------------------
# private DNS
# ---------------------------------------------------------------------------

resource "aws_route53_zone" "internal" {
  name = local.internal_zone

  vpc {
    vpc_id = aws_vpc.main.id
  }

  # A private zone is not a public delegation, so no DNSSEC story here.
  comment = "Internal service discovery for tf-tests-network"
}

# RFC1918 literals, so the scanner's endpoint discovery classifies these
# private and skips the port scan.
resource "aws_route53_record" "service" {
  for_each = {
    api   = "10.20.10.10"
    cache = "10.20.10.20"
    db    = "10.20.20.10"
  }

  zone_id = aws_route53_zone.internal.zone_id
  name    = "${each.key}.${local.internal_zone}"
  type    = "A"
  ttl     = 60
  records = [each.value]
}

# ---------------------------------------------------------------------------
# TLS
# ---------------------------------------------------------------------------

# LocalStack issues this without a real DNS challenge. Against a real account
# validation would block the apply, which is why there is no
# aws_acm_certificate_validation here.
resource "aws_acm_certificate" "internal" {
  domain_name       = "*.${local.internal_zone}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = { Name = "tf-tests-internal-wildcard" }
}

# ---------------------------------------------------------------------------
# outputs - consumed by the other workspaces' docs, not wired automatically.
# ---------------------------------------------------------------------------

output "vpc_id" {
  description = "VPC the other fixtures would attach to."
  value       = aws_vpc.main.id
}

output "subnet_ids_by_tier" {
  description = "Subnet ids grouped by tier."
  value = {
    for tier in keys(local.tiers) :
    tier => [for k, v in local.subnets : aws_subnet.tier[k].id if v.tier == tier]
  }
}

output "app_security_group_id" {
  description = "Application-tier security group."
  value       = aws_security_group.app.id
}

output "internal_zone_name" {
  description = "Private hosted zone name."
  value       = aws_route53_zone.internal.name
}
