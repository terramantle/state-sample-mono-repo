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
  # No prefix and no repo slug: each workspace is named by its stack path alone
  # (`stacks/network`). That is unique only while this is the one repo in the
  # org with these stack paths; set `repo` if a second one appears.
  # workspace_prefix = "team-"
  # repo = "my-repo"
  # What joins the parts of a workspace name. "/" keeps the repo's layout:
  # `stacks/network`, not `stacks-network`. Every run of other characters in a
  # stack path becomes the separator, a hyphen included.
  workspace_separator = "/"
}

ci {
  engine         = "tofu"
  # Plan and apply install the SAME version — a saved plan is only valid for the
  # binary that produced it. The first entry is the one CI uses.
  tofu_versions  = ["1.13.2"]
  auth           = "oidc"
  lint           = true
  # Off on purpose: these stacks pin old, at-risk provider versions as scanner
  # fixtures, so the posture gate would fail every run. The lock files are still
  # published and the posture still shows in the portal.
  security_scan  = false
  docs           = true
  versioning     = "conventional"
  default_branch = "main"
  runner         = "ubuntu-latest"
  pr_comment     = true
  change_base    = "auto"
  # Run from the repo root before OpenTofu in every job that plans or applies:
  # whatever the stacks need running first, such as an emulator.
  # A container that will not start says why only in its own log, so print it.
  setup          = "docker compose -f stacks/docker-compose.yml up -d --wait || { docker compose -f stacks/docker-compose.yml logs --tail 80; exit 1; }"
  # CI secrets the setup command reads from its environment.
  setup_secrets  = ["LOCALSTACK_AUTH_TOKEN"]
}
