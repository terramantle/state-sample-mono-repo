terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source = "registry.opentofu.org/hashicorp/aws"
      # Pinned to 5.x across every workspace so one lockfile idiom applies.
      # insecure-legacy additionally REQUIRES 5.x: the deprecated
      # aws_s3_bucket `acl` argument it trips scanners with was removed in 6.x.
      version = "~> 5.0"
    }
    # Both served by Terramantle itself, org-in-the-host.
    random = {
      source  = "acme-demo.registry.terramantle.dev/hashicorp/random"
      version = "~> 3.9"
    }
    tls = {
      source  = "acme-demo.registry.terramantle.dev/hashicorp/tls"
      version = ">= 4.0"
    }
  }
}
