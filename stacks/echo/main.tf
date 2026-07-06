# echo stack - consumes the http-echo module from the Terramantle registry.
#
# DELIBERATELY interesting for the state scanner: the fetched response body
# (your egress IP, by default) is stored in this stack's state
# (state-sample-echo workspace), so the endpoint_scan should surface the
# external endpoint. That is the point of this stack.

module "this" {
  source  = "registry.terramantle.dev/acme-demo/http-echo/http"
  version = "~> 1.0"
  url     = "https://httpbin.org/status/200"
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
