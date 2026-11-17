# Die Hetzner-Cloud-Firewall filtert nur das öffentliche Interface.
# Cluster-interner Verkehr läuft über das private Netz.
locals {
  firewall_rules = [
    { description = "SSH (nur Admins)", protocol = "tcp", port = "22", source_ips = var.admin_cidrs },
    { description = "Kubernetes API (nur Admins)", protocol = "tcp", port = "6443", source_ips = var.admin_cidrs },
    { description = "HTTP (Ingress)", protocol = "tcp", port = "80", source_ips = local.anywhere },
    { description = "HTTPS (Ingress)", protocol = "tcp", port = "443", source_ips = local.anywhere },
    { description = "ICMP", protocol = "icmp", port = null, source_ips = local.anywhere },
  ]
}

resource "hcloud_firewall" "cluster" {
  name   = "${var.cluster_name}-fw"
  labels = local.common_labels

  dynamic "rule" {
    for_each = local.firewall_rules
    content {
      description = rule.value.description
      direction   = "in"
      protocol    = rule.value.protocol
      port        = rule.value.port
      source_ips  = rule.value.source_ips
    }
  }
}
