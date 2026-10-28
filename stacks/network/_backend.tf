// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-network"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-network.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-network.lock"
    username       = "terramantle-bot"
  }
}
