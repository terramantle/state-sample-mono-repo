// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-insecure-legacy"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-insecure-legacy.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-insecure-legacy.lock"
    username       = "terramantle-bot"
  }
}
