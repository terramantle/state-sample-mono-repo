// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-data-platform"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-data-platform.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-data-platform.lock"
    username       = "terramantle-ci"
  }
}
