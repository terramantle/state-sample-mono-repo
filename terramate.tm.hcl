# Root Terramate config for the state sample monorepo.
#
# Two responsibilities live here so that forking is a one-line change:
#   1. `globals` - the Terramantle org slug and backend host. Change `tm_org`
#      to point the whole repo at your own Terramantle org.
#   2. `generate_hcl "_backend.tf"` - emitted into EVERY stack, wiring each one
#      to its own Terramantle HTTP-backend workspace. One stack = one workspace
#      = one independently versioned and scanned state.
#
# Run `terramate generate` after changing anything here to refresh every stack's
# committed `_backend.tf`.

terramate {
  config {
    # Change detection is git-based; this is the branch CI diffs against.
    git {
      default_branch = "main"
    }
  }
}

globals {
  # The only value to change when you fork this repo: your Terramantle org slug.
  tm_org = "acme-demo"

  backend_host = "registry.terramantle.dev"

  # Each stack's remote-state workspace name. Namespaced so it is obvious in the
  # Terramantle UI that these came from the state sample repo.
  workspace = "state-sample-${terramate.stack.name}"
}

# Generated into every stack as `_backend.tf`. This is the Terraform HTTP
# backend pointing at the stack's own Terramantle workspace.
#
#   address / lock_address / unlock_address  -> /state/<org>/<workspace>(.lock)
#
# AUTH (HTTP Basic): the token travels in the PASSWORD. `username` is fixed here
# (the backend ignores its value); the password is supplied at runtime via
# TF_HTTP_PASSWORD and is never committed. The Terramantle backend accepts both
# a Zitadel token (local use) and a GitHub Actions OIDC token (CI) in that
# password - it inspects the token's issuer and routes OIDC tokens to the VCS
# trust path even when they arrive as Basic. See .github/workflows/*.yml.
generate_hcl "_backend.tf" {
  content {
    terraform {
      backend "http" {
        address        = "https://${global.backend_host}/state/${global.tm_org}/${global.workspace}"
        lock_address   = "https://${global.backend_host}/state/${global.tm_org}/${global.workspace}.lock"
        unlock_address = "https://${global.backend_host}/state/${global.tm_org}/${global.workspace}.lock"
        username       = "terramantle-bot"
      }
    }
  }
}
