// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/network"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/network.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/network.lock"
    username       = "terramantle-ci"
  }
}
