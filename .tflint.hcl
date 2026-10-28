# tflint configuration. Scaffolded by terramantle; yours to edit.
#
# In recursive mode tflint resolves a relative --config per directory, so CI
# passes this file as an absolute path and every stack shares it.
config {
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}
