resource "contabo_secret" "ssh" {
  name  = "${var.display_name}-admin"
  type  = "ssh"
  value = var.ssh_public_key
}

resource "contabo_instance" "node" {
  display_name = var.display_name
  product_id   = var.product_id
  region       = var.region
  image_id     = var.image_id
  period       = var.period
  default_user = "admin"
  ssh_keys     = [contabo_secret.ssh.id]

  user_data = templatefile("${path.module}/cloud-init.yaml.tftpl", {
    admin_cidr  = var.admin_cidr
    k3s_channel = var.k3s_channel
  })

  # Destroying cancels the contract; changing image_id/ssh_keys/user_data reinstalls the server
  lifecycle {
    prevent_destroy = true
  }
}
