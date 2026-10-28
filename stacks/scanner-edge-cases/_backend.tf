// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-scanner-edge-cases"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-scanner-edge-cases.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-scanner-edge-cases.lock"
    username       = "terramantle-ci"
  }
}
