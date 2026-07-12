# greeting stack - consumes the random-pet module from the Terramantle registry.
#
# Cloud-free: applies instantly and writes its state to the
# state-sample-greeting workspace on the Terramantle HTTP backend (see the
# generated _backend.tf).

# CI sets nonce per run (github.run_id) so the pet name regenerates on every
# scheduled apply, bumping this workspace's state serial. Empty by default so a
# local/manual run is unchanged (prefix stays "demox").
variable "nonce" {
  description = "Per-run value from CI that forces state to change; empty locally"
  type        = string
  default     = ""
}

module "this" {
  source      = "registry.terramantle.dev/acme-demo/random-pet/random"
  version     = "~> 1.0"
  prefix      = var.nonce == "" ? "demox" : "demox-${var.nonce}"
  word_length = 3
}

output "one_week_from_now" {
  value = time_offset.example.rfc3339
}


resource "time_offset" "example" {
  offset_days = 7
}

output "unique_name" {
  description = "The generated pet name with a random suffix"
  value       = module.this.unique_name
}
