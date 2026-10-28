// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/event-pipeline"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/event-pipeline.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/event-pipeline.lock"
    username       = "terramantle-ci"
  }
}
