// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-greeting"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-greeting.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-greeting.lock"
    username       = "terramantle-bot"
  }
}
