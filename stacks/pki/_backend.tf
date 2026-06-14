// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-pki"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-pki.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-pki.lock"
    username       = "terramantle-bot"
  }
}
