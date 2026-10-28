// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-data-platform"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-data-platform.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-data-platform.lock"
    username       = "terramantle-bot"
  }
}
