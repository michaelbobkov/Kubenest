output "control_plane_ipv4" {
  description = "Öffentliche IPv4 der Control Plane."
  value       = hcloud_server.control_plane.ipv4_address
}

output "agent_ipv4" {
  description = "Öffentliche IPv4-Adressen der Worker."
  value       = [for s in hcloud_server.agent : s.ipv4_address]
}

output "kube_api_endpoint" {
  description = "Endpoint der Kubernetes-API (nur aus admin_cidrs erreichbar)."
  value       = "https://${hcloud_server.control_plane.ipv4_address}:6443"
}

output "ansible_inventory" {
  description = "Ansible-Inventory (YAML). Schreiben mit: terraform output -raw ansible_inventory > ../ansible/inventory/hosts.yml"
  value = yamlencode({
    all = {
      vars = {
        ansible_user = var.admin_user
      }
      children = {
        k3s_server = {
          hosts = {
            (hcloud_server.control_plane.name) = {
              ansible_host = hcloud_server.control_plane.ipv4_address
              private_ip   = local.control_plane_private_ip
            }
          }
        }
        k3s_agent = {
          hosts = {
            for i, s in hcloud_server.agent : s.name => {
              ansible_host = s.ipv4_address
              private_ip   = local.agent_private_ips[i]
            }
          }
        }
        k3s_cluster = {
          children = {
            k3s_server = {}
            k3s_agent  = {}
          }
        }
      }
    }
  })
}
