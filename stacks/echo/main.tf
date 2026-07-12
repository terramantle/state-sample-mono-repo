# echo stack - consumes the http-echo module from the Terramantle registry.
#
# DELIBERATELY interesting for the state scanner: the fetched response body
# (your egress IP, by default) is stored in this stack's state
# (state-sample-echo workspace), so the endpoint_scan should surface the
# external endpoint. That is the point of this stack.

# The status code is a variable so CI can rotate it (200/400/500) on each
# scheduled apply, which changes data.http.echo and pushes a new state serial.
# Defaults to 200 so a local/manual `tofu` run with no TF_VAR set is unchanged.
variable "echo_status" {
  description = "HTTP status code httpbin should return (rotated by CI to churn state)"
  type        = string
  default     = "200"
}

module "this" {
  source  = "registry.terramantle.dev/acme-demo/http-echo/http"
  version = "~> 1.0"
  url     = "https://httpbin.org/status/${var.echo_status}"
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
