// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-serverless-api"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-serverless-api.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-serverless-api.lock"
    username       = "terramantle-bot"
  }
}
