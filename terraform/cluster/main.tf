resource "flux_bootstrap_git" "this" {
  path             = "clusters/prod"
  components_extra = ["image-reflector-controller", "image-automation-controller"]
}

resource "kubernetes_secret" "sops_age" {
  metadata {
    name      = "sops-age"
    namespace = flux_bootstrap_git.this.namespace
  }
  data = {
    "age.agekey" = file("${path.module}/${var.age_key_file}")
  }
}
