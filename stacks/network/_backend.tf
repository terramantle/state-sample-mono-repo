// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-network"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-network.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-network.lock"
    username       = "terramantle-ci"
  }
}
