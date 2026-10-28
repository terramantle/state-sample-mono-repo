// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-hardened-baseline"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-hardened-baseline.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-hardened-baseline.lock"
    username       = "terramantle-bot"
  }
}
