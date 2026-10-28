// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-insecure-legacy"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-insecure-legacy.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-mono-repo-stacks-insecure-legacy.lock"
    username       = "terramantle-ci"
  }
}
