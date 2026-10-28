// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-hardened-baseline"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-hardened-baseline.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-hardened-baseline.lock"
    username       = "terramantle-ci"
  }
}
