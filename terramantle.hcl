# managed by terramantle · template=manifest · v=1
# Repo manifest written by `terramantle init`, read by init/upgrade/publish.
# See docs/cli/SCAFFOLD-PUBLISH-AUTH.md §1.
terramantle {
  structure = "poly"
  artefact  = "workspaces"
  org       = "acme-demo"
  # api_url defaults to the discovery value; set only to pin a non-prod registry.
  # api_url = "https://registry.terramantle.dev"
}

vcs {
  provider = "github"
}

ci {
  terraform_versions = ["1.7", "1.9"]
  tofu               = true
  auth               = "oidc"
  lint               = true
  security_scan      = true
  terraform_docs     = true
  versioning         = "conventional"
}
