resource "hcloud_ssh_key" "admin" {
  name       = "${var.cluster_name}-admin"
  public_key = trimspace(var.ssh_public_key)
  labels     = local.common_labels
}

resource "hcloud_placement_group" "cluster" {
  name   = "${var.cluster_name}-spread"
  type   = "spread"
  labels = local.common_labels
}

resource "hcloud_server" "control_plane" {
  name               = "${var.cluster_name}-cp-1"
  image              = var.image
  server_type        = var.control_plane_server_type
  location           = var.location
  ssh_keys           = [hcloud_ssh_key.admin.id]
  firewall_ids       = [hcloud_firewall.cluster.id]
  placement_group_id = hcloud_placement_group.cluster.id
  user_data          = local.cloud_init
  delete_protection  = var.enable_protection
  rebuild_protection = var.enable_protection
  labels             = merge(local.common_labels, { role = "control-plane" })

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  network {
    network_id = hcloud_network.this.id
    ip         = local.control_plane_private_ip
  }

  # Server erst nach dem Subnetz anlegen, sonst schlägt die private IP-Zuweisung fehl.
  depends_on = [hcloud_network_subnet.nodes]

  lifecycle {
    # cloud-init läuft nur beim ersten Boot; Änderungen sollen keinen Server-Neubau auslösen.
    ignore_changes = [user_data, ssh_keys, image]
  }
}

resource "hcloud_server" "agent" {
  count = var.agent_count

  name               = "${var.cluster_name}-agent-${count.index + 1}"
  image              = var.image
  server_type        = var.agent_server_type
  location           = var.location
  ssh_keys           = [hcloud_ssh_key.admin.id]
  firewall_ids       = [hcloud_firewall.cluster.id]
  placement_group_id = hcloud_placement_group.cluster.id
  user_data          = local.cloud_init
  labels             = merge(local.common_labels, { role = "agent" })

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  network {
    network_id = hcloud_network.this.id
    ip         = local.agent_private_ips[count.index]
  }

  depends_on = [hcloud_network_subnet.nodes]

  lifecycle {
    ignore_changes = [user_data, ssh_keys, image]
  }
}
