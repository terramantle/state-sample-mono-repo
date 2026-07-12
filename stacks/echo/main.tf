
module "this" {
  source  = "registry.terramantle.dev/acme-demo/http-echo/http"
  version = "~> 1.0"
  url     = "https://postman-echo.com/get?foo1=bar1&foo2=${time_offset.example.rfc3339}"
}
resource "time_offset" "example" {
  offset_days = 7
}

output "one_week_from_now" {
  value = time_offset.example.rfc3339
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
