# managed by terramantle · template=manifest · v=2
# Repo manifest written by `terramantle init`, read by init/upgrade/publish.
# See docs/cli/SCAFFOLD-PUBLISH-AUTH.md §1.
terramantle {
  structure = "mono"
  artefact  = "workspaces"
  org       = "acme-demo"
  # api_url defaults to the discovery value; set only to pin a non-prod registry.
  # api_url = "https://registry.terramantle.dev"
}

vcs {
  provider = "github"
}

# MONO only — each match is an independently versioned artefact (tag: <name>/vX.Y.Z).
discovery {
  include = ["stacks/*"]
  exclude = []
}

# WORKSPACES only. `terramate generate` owns each stack's _backend.tf, so the
# scaffolder does not write per-stack backends. Run `terramate generate` after
# editing terramate.tm.hcl and commit the result — CI fails on drift.
terramate {
  version        = "0.17.3"
  # Optional prefix on each stack's workspace, so a shared org can tell one
  # repo's workspaces from another's: "state-sample-" binds the `network` stack
  # to the `state-sample-network` workspace. Omit for the bare stack name.
  workspace_prefix = "state-sample-"
}

ci {
  engine         = "tofu"
  # Plan and apply install the SAME version — a saved plan is only valid for the
  # binary that produced it. The first entry is the one CI uses.
  tofu_versions  = ["1.13.2"]
  auth           = "oidc"
  lint           = true
  security_scan  = true
  docs           = true
  versioning     = "conventional"
  default_branch = "main"
  runner         = "ubuntu-latest"
  pr_comment     = true
  change_base    = "auto"
}
