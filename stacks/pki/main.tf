# pki stack - consumes the three-tier-pki module from the Terramantle registry.
#
# DELIBERATELY interesting for the state scanner: the root, intermediate, and
# issuing CA private keys (plus the leaf key) are all stored in this stack's
# state (state-sample-pki workspace), so trufflehog should flag a layered set of
# secrets. That is the point of this stack.

# CI sets nonce per run (github.run_id). Folding it into the leaf CN/SAN
# re-issues the leaf cert every scheduled apply, bumping this workspace's state
# serial. The CA keys have no keeper so the layered trufflehog secrets stay put
# while state still churns. Empty default keeps a local/manual run unchanged.
variable "nonce" {
  description = "Per-run value from CI that forces state to change; empty locally"
  type        = string
  default     = ""
}

locals {
  leaf_cn = var.nonce == "" ? "service.state-sample.terramantle.dev" : "service-${var.nonce}.state-sample.terramantle.dev"
}

module "this" {
  source  = "registry.terramantle.dev/acme-demo/three-tier-pki/tls"
  version = "~> 1.0"

  org_name         = "State Sample"
  key_algorithm    = "ECDSA"
  leaf_common_name = local.leaf_cn
  leaf_dns_names   = [local.leaf_cn]
}

output "root_cert_pem" {
  description = "Root CA certificate (safe to expose)"
  value       = module.this.root_cert_pem
}


output "ca_bundle_pem" {
  description = "Issuing -> intermediate -> root CA chain"
  value       = module.this.ca_bundle_pem
}

output "full_chain_pem" {
  description = "Leaf certificate followed by the full CA chain"
  value       = module.this.full_chain_pem
}

output "one_week_from_now" {
  value = time_offset.example.rfc3339
}


resource "time_offset" "example" {
  offset_days = 7
}


