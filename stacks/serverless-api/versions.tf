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
    archive = {
      source  = "registry.opentofu.org/hashicorp/archive"
      version = "~> 2.4"
    }
  }
}
