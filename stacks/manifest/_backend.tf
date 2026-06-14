// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-manifest"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-manifest.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-manifest.lock"
    username       = "terramantle-bot"
  }
}
