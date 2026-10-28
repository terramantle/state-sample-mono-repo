terraform {
  # Terramantle's own TF HTTP state backend. The credential comes from
  # TF_HTTP_PASSWORD (a terramantle-bot token with state write on this org) -
  # never in this file. See ../README.md "Credentials".
  #
  # The backend strips a trailing ".lock", so address and lock_address below
  # address the SAME workspace row. Do not "fix" them to differ.
  backend "http" {
    address        = "https://registry.terramantle.dev/state/acme-demo/tf-tests-data-platform"
    lock_address   = "https://registry.terramantle.dev/state/acme-demo/tf-tests-data-platform.lock"
    unlock_address = "https://registry.terramantle.dev/state/acme-demo/tf-tests-data-platform.lock"
    username       = "terramantle-bot"
    lock_method    = "LOCK"
    unlock_method  = "UNLOCK"
  }

  required_version = ">= 1.6"

  required_providers {
    aws = {
      source = "registry.opentofu.org/hashicorp/aws"
      # Pinned to 5.x across every workspace so one lockfile idiom applies.
      # insecure-legacy additionally REQUIRES 5.x: the deprecated
      # aws_s3_bucket `acl` argument it trips scanners with was removed in 6.x.
      version = "~> 5.0"
    }
    # Upstream on purpose. `random` is incidental here - it only generates
    # passwords - so this workspace stays init-able without org registry
    # credentials. The workspaces that deliberately exercise Terramantle's own
    # provider registry are ../insecure-legacy and ../scanner-edge-cases.
    random = {
      source  = "registry.opentofu.org/hashicorp/random"
      version = "~> 3.6"
    }
  }
}
