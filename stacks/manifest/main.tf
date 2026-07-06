# manifest stack - consumes the local-manifest module from the Terramantle
# registry.
#
# Cloud-free: renders a JSON manifest to a local file and writes its state to
# the state-sample-manifest workspace. Contributes ordinary non-secret data for
# the state scanner to walk.

module "this" {
  source      = "registry.terramantle.dev/acme-demo/local-manifest/local"
  version     = "~> 1.0"
  app_name    = "state-sample"
  environment = "sandbox"
  metadata = {
    owner = "platform"
    stack = "manifest"
  }
}


output "release_id" {
  description = "The random release id embedded in the manifest"
  value       = module.this.release_id
}
