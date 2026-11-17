locals {
  anywhere = ["0.0.0.0/0", "::/0"]

  common_labels = merge(var.labels, {
    project = "project10"
    cluster = var.cluster_name
  })

  control_plane_private_ip = cidrhost(var.subnet_cidr, 10)
  agent_private_ips        = [for i in range(var.agent_count) : cidrhost(var.subnet_cidr, 20 + i)]

  cloud_init = templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
    admin_user     = var.admin_user
    ssh_public_key = trimspace(var.ssh_public_key)
  })
}
