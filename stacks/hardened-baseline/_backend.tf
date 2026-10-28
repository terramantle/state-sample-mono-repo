// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/hardened-baseline"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/hardened-baseline.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/hardened-baseline.lock"
    username       = "terramantle-ci"
  }
}
