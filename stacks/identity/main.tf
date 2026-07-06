# identity stack - consumes the tls-keypair module from the Terramantle
# registry.
#
# DELIBERATELY interesting for the state scanner: the generated private key is
# stored in this stack's state (state-sample-identity workspace), so the
# trufflehog scanner should flag it. That is the point of this stack.

module "this" {
  source      = "registry.terramantle.dev/acme-demo/tls-keypair/tls"
  version     = "~> 1.0"
  algorithm   = "ED25519"
  common_name = "identityx.state-sample.terramantle.dev"
}

output "public_key_openssh" {
  description = "OpenSSH public key (safe to expose)"
  value       = module.this.public_key_openssh
}


output "cert_pem" {
  description = "Self-signed certificate"
  value       = module.this.cert_pem
}

