variable "contabo_client_id" {
  type      = string
  sensitive = true
}

variable "contabo_client_secret" {
  type      = string
  sensitive = true
}

variable "contabo_api_user" {
  type = string
}

variable "contabo_api_password" {
  type      = string
  sensitive = true
}

variable "display_name" {
  type    = string
  default = "pennsplus-prod"
}

variable "product_id" {
  type        = string
  description = "Contabo product id for the 6 vCPU / 12 GB plan, see https://contabo.com/en/product-list/?show_ids=true"
}

variable "image_id" {
  type        = string
  description = "Ubuntu 24.04 image id, from `cntb get images`"
}

variable "region" {
  type    = string
  default = "EU"
}

variable "period" {
  type        = number
  default     = 1
  description = "Contract period in months (1, 3, 6 or 12)"
}

variable "ssh_public_key" {
  type        = string
  description = "Public key installed for the admin user"
}

variable "admin_cidr" {
  type        = string
  description = "CIDR allowed to reach the Kubernetes API (6443), e.g. 203.0.113.7/32"
}

variable "k3s_channel" {
  type    = string
  default = "stable"
}
