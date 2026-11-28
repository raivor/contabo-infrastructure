variable "kubeconfig_path" {
  type    = string
  default = "~/.kube/contabo.yaml"
}

variable "github_owner" {
  type    = string
  default = "raivor"
}

variable "github_repository" {
  type    = string
  default = "contabo-infrastructure"
}

variable "git_branch" {
  type    = string
  default = "main"
}

variable "github_token" {
  type        = string
  sensitive   = true
  description = "GitHub PAT with repo scope; Flux keeps it in the cluster to pull and to push image updates"
}

variable "age_key_file" {
  type        = string
  default     = "../../age.agekey"
  description = "Private age key (age-keygen output) that Flux uses to decrypt SOPS secrets"
}
