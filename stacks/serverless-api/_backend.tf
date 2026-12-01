// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/stacks/serverless/api"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/stacks/serverless/api.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/stacks/serverless/api.lock"
    username       = "terramantle-ci"
  }
}
