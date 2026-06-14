// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-identity"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-identity.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-identity.lock"
    username       = "terramantle-bot"
  }
}
