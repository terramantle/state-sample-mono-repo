// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-event-pipeline"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-event-pipeline.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-event-pipeline.lock"
    username       = "terramantle-bot"
  }
}
