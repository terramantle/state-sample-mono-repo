terraform {
  backend "http" {
    # Terramantle HTTP state backend. `terramantle state publish`
    # uploads this workspace's .terraform.lock.hcl to the registry.
    address = "https://registry.terramantle.dev/state/acme-demo/example"
  }
}
