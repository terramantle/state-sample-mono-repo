# echo stack - consumes the http-echo module from the Terramantle registry.
#
# DELIBERATELY interesting for the state scanner: the fetched response body
# (your egress IP, by default) is stored in this stack's state
# (state-sample-echo workspace), so the endpoint_scan should surface the
# external endpoint. That is the point of this stack.

# CI rotates the status code (200/400/500) each scheduled apply, which changes
# data.http.echo and pushes a new state serial. Defaults to 200 so a local /
# manual `tofu` run with no TF_VAR set is unchanged.
variable "echo_status" {
  description = "HTTP status code the echo endpoint returns (rotated by CI to churn state)"
  type        = string
  default     = "200"
}

# Per-run nonce from CI (empty locally). Carried in the query string so the
# fetched URL - and the response body stored in state - changes every run even
# when the rotated status code repeats.
variable "nonce" {
  description = "Per-run value from CI that forces state to change; empty locally"
  type        = string
  default     = ""
}

# Points at Terramantle's own /echo-status endpoint, not httpbin.org. httpbin is
# a flaky community service and an outage there fails the apply while holding the
# state lock (it did: run 29193634343 timed out on GET httpbin.org/status/200).
# The worker endpoint is self-hosted, always up, returns the requested code, and
# reflects the nonce query back into the body that lands in state.
module "this" {
  source  = "registry.terramantle.dev/acme-demo/http-echo/http"
  version = "~> 1.0"
  url     = "https://httpbin.org/status/${var.echo_status}?n=${var.nonce}"
}

output "status_code" {
  description = "HTTP status code returned by the fetched URL"
  value       = module.this.status_code
}

# Sensitive: the response body (your egress IP) lands in state on purpose for
# the scanner to find. Do NOT also dump it into the public CI apply log.
output "response_body" {
  description = "The fetched response body (stored in state)"
  value       = module.this.response_body
  sensitive   = true
}
