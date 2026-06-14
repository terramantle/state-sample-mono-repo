# pki stack - consumes the three-tier-pki module from the Terramantle registry.
#
# DELIBERATELY interesting for the state scanner: the root, intermediate, and
# issuing CA private keys (plus the leaf key) are all stored in this stack's
# state (state-sample-pki workspace), so trufflehog should flag a layered set of
# secrets. That is the point of this stack.

module "this" {
  source  = "registry.terramantle.dev/acme-demo/three-tier-pki/tls"
  version = "~> 1.0"

  org_name         = "State Sample"
  key_algorithm    = "ECDSA"
  leaf_common_name = "service.state-sample.terramantle.dev"
  leaf_dns_names   = ["service.state-sample.terramantle.dev"]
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


