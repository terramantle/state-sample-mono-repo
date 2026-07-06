# greeting stack - consumes the random-pet module from the Terramantle registry.
#
# Cloud-free: applies instantly and writes its state to the
# state-sample-greeting workspace on the Terramantle HTTP backend (see the
# generated _backend.tf).

module "this" {
  source      = "registry.terramantle.dev/acme-demo/random-pet/random"
  version     = "~> 1.0"
  prefix      = "demox"
  word_length = 3
}


output "unique_name" {
  description = "The generated pet name with a random suffix"
  value       = module.this.unique_name
}
