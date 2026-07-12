# manifest stack - consumes the local-manifest module from the Terramantle
# registry.
#
# Cloud-free: renders a JSON manifest to a local file and writes its state to
# the state-sample-manifest workspace. Contributes ordinary non-secret data for
# the state scanner to walk.

# CI sets nonce per run (github.run_id) so a run_id key lands in the manifest
# metadata, changing the rendered manifest and this workspace's state serial on
# every scheduled apply. Empty by default so a local/manual run is unchanged.
variable "nonce" {
  description = "Per-run value from CI that forces state to change; empty locally"
  type        = string
  default     = ""
}

module "this" {
  source      = "registry.terramantle.dev/acme-demo/local-manifest/local"
  version     = "~> 1.0"
  app_name    = "state-sample"
  environment = "sandbox"
  metadata = merge(
    {
      owner = "platform"
      stack = "manifest"
    },
    var.nonce == "" ? {} : { run_id = var.nonce },
  )
}


output "release_id" {
  description = "The random release id embedded in the manifest"
  value       = module.this.release_id
}

output "one_week_from_now" {
  value = time_offset.example.rfc3339
}


resource "time_offset" "example" {
  offset_days = 7
}
