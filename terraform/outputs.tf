output "ip" {
  value = contabo_instance.node.ip_config[0].v4[0].ip
}

output "ssh" {
  value = "ssh ubuntu@${contabo_instance.node.ip_config[0].v4[0].ip}"
}
