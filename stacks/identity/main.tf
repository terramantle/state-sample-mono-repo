# identity stack - consumes the tls-keypair module from the Terramantle
# registry.
#
# DELIBERATELY interesting for the state scanner: the generated private key is
# stored in this stack's state (state-sample-identity workspace), so the
# trufflehog scanner should flag it. That is the point of this stack.

# CI sets nonce per run (github.run_id). Folding it into the cert common name
# re-signs the self-signed cert every scheduled apply, bumping this workspace's
# state serial. The private key itself has no keeper so it stays put - the
# trufflehog demo secret is stable while state still churns. Empty default keeps
# a local/manual run unchanged.
variable "nonce" {
  description = "Per-run value from CI that forces state to change; empty locally"
  type        = string
  default     = ""
}

module "this" {
  source      = "registry.terramantle.dev/acme-demo/tls-keypair/tls"
  version     = "~> 1.0"
  algorithm   = "ED25519"
  common_name = var.nonce == "" ? "identityx.state-sample.terramantle.dev" : "identityx-${var.nonce}.state-sample.terramantle.dev"
}

output "public_key_openssh" {
  description = "OpenSSH public key (safe to expose)"
  value       = module.this.public_key_openssh
}


output "cert_pem" {
  description = "Self-signed certificate"
  value       = module.this.cert_pem
}


output "one_week_from_now" {
  value = time_offset.example.rfc3339
}


resource "time_offset" "example" {
  offset_days = 7
}
