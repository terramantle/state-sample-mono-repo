// TERRAMATE: GENERATED AUTOMATICALLY DO NOT EDIT

terraform {
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/state-sample-echo"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/state-sample-echo.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/state-sample-echo.lock"
    username       = "terramantle-bot"
  }
}
