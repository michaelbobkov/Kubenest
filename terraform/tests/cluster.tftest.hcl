# Unit-Tests für die Hetzner-Infrastruktur (siehe docs/spec/services/infrastructure.md, Abschnitt 10).
# Laufen vollständig gegen einen Mock-Provider: kein Token, keine Cloud-Kosten.

mock_provider "hcloud" {
  # Hetzner-IDs sind numerisch; der Mock würde sonst zufällige Strings erzeugen.
  mock_resource "hcloud_network" {
    defaults = { id = "1001" }
  }
  mock_resource "hcloud_network_subnet" {
    defaults = { id = "1001-10.0.1.0/24" }
  }
  mock_resource "hcloud_ssh_key" {
    defaults = { id = "2001" }
  }
  mock_resource "hcloud_firewall" {
    defaults = { id = "3001" }
  }
  mock_resource "hcloud_placement_group" {
    defaults = { id = "4001" }
  }
  mock_resource "hcloud_server" {
    defaults = {
      id           = "5001"
      ipv4_address = "203.0.113.10"
      ipv6_address = "2001:db8::1"
    }
  }
}

variables {
  cluster_name   = "test"
  admin_cidrs    = ["198.51.100.0/24"]
  ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOnlyAKeyForUnitTests0000000000000000000000 test@example"
}

# T-TF-01
run "rejects_admin_cidrs_open_to_the_world_ipv4" {
  command = plan
  variables {
    admin_cidrs = ["0.0.0.0/0"]
  }
  expect_failures = [var.admin_cidrs]
}

run "rejects_admin_cidrs_open_to_the_world_ipv6" {
  command = plan
  variables {
    admin_cidrs = ["198.51.100.0/24", "::/0"]
  }
  expect_failures = [var.admin_cidrs]
}

run "rejects_admin_cidrs_with_zero_prefix" {
  command = plan
  variables {
    admin_cidrs = ["10.0.0.0/0"]
  }
  expect_failures = [var.admin_cidrs]
}

run "rejects_admin_cidrs_split_world" {
  command = plan
  variables {
    admin_cidrs = ["0.0.0.0/1", "128.0.0.0/1"]
  }
  expect_failures = [var.admin_cidrs]
}

run "rejects_admin_cidrs_very_broad_ipv6" {
  command = plan
  variables {
    admin_cidrs = ["2000::/3"]
  }
  expect_failures = [var.admin_cidrs]
}

# T-TF-07
run "rejects_too_many_agents" {
  command = plan
  variables {
    agent_count = 11
  }
  expect_failures = [var.agent_count]
}

run "rejects_negative_agents" {
  command = plan
  variables {
    agent_count = -1
  }
  expect_failures = [var.agent_count]
}

# T-TF-08
run "rejects_invalid_ssh_key" {
  command = plan
  variables {
    ssh_public_key = "not-a-key"
  }
  expect_failures = [var.ssh_public_key]
}

# T-TF-02
run "firewall_exposes_only_expected_ports" {
  assert {
    condition     = toset([for r in hcloud_firewall.cluster.rule : r.port if r.port != null]) == toset(["22", "80", "443", "6443"])
    error_message = "Die Firewall darf nur die Ports 22, 80, 443 und 6443 öffnen."
  }

  assert {
    condition = alltrue([
      for r in hcloud_firewall.cluster.rule :
      toset(r.source_ips) == toset(var.admin_cidrs)
      if contains(["22", "6443"], r.port == null ? "" : r.port)
    ])
    error_message = "SSH (22) und Kube-API (6443) müssen auf admin_cidrs beschränkt sein."
  }

  assert {
    condition     = alltrue([for r in hcloud_firewall.cluster.rule : r.direction == "in"])
    error_message = "Es dürfen nur eingehende Regeln definiert sein (ausgehend bleibt offen)."
  }

  assert {
    condition     = length([for r in hcloud_firewall.cluster.rule : r if r.protocol == "icmp"]) == 1
    error_message = "ICMP muss erlaubt sein (Erreichbarkeit/PMTU)."
  }
}

# T-TF-03
run "creates_agents_in_private_network" {
  variables {
    agent_count = 3
  }

  assert {
    condition     = length(hcloud_server.agent) == 3
    error_message = "Es müssen genau agent_count Worker erstellt werden."
  }

  assert {
    condition = alltrue([
      for s in concat([hcloud_server.control_plane], hcloud_server.agent) :
      length(s.network) == 1 && alltrue([for n in s.network : cidrhost(var.subnet_cidr, 0) == cidrhost("${n.ip}/24", 0)])
    ])
    error_message = "Alle Server müssen genau ein privates Netz mit IP im Subnetz haben."
  }

  assert {
    condition     = length(distinct([for s in hcloud_server.agent : one([for n in s.network : n.ip])])) == 3
    error_message = "Private IPs der Worker müssen eindeutig sein."
  }
}

# T-TF-04
run "control_plane_is_protected_by_default" {
  assert {
    condition     = hcloud_server.control_plane.delete_protection && hcloud_server.control_plane.rebuild_protection
    error_message = "Delete-/Rebuild-Protection muss für die Control Plane per Default aktiv sein."
  }
}

# T-TF-05
run "cloud_init_hardens_ssh" {
  command = plan

  assert {
    condition     = strcontains(local.cloud_init, "PermitRootLogin no") && strcontains(local.cloud_init, "PasswordAuthentication no")
    error_message = "cloud-init muss Root-Login und Passwort-Login deaktivieren."
  }

  assert {
    condition     = yamldecode(local.cloud_init).users[0].name == "ops" && yamldecode(local.cloud_init).ssh_pwauth == false
    error_message = "cloud-init muss den Admin-User 'ops' anlegen und ssh_pwauth deaktivieren."
  }

  assert {
    condition     = yamldecode(local.cloud_init).disable_root == true
    error_message = "cloud-init muss disable_root setzen."
  }
}

# T-TF-06
run "outputs_ansible_inventory" {
  variables {
    agent_count = 2
  }

  assert {
    condition     = yamldecode(output.ansible_inventory).all.vars.ansible_user == "ops"
    error_message = "Inventory muss ansible_user=ops setzen."
  }

  assert {
    condition     = length(yamldecode(output.ansible_inventory).all.children.k3s_server.hosts) == 1
    error_message = "Inventory muss genau einen k3s_server enthalten."
  }

  assert {
    condition     = length(yamldecode(output.ansible_inventory).all.children.k3s_agent.hosts) == 2
    error_message = "Inventory muss alle Worker in k3s_agent enthalten."
  }

  assert {
    condition = alltrue([
      for h in values(yamldecode(output.ansible_inventory).all.children.k3s_agent.hosts) :
      startswith(h.private_ip, "10.0.1.") && h.ansible_host == "203.0.113.10"
    ])
    error_message = "Inventory-Hosts brauchen ansible_host (öffentlich) und private_ip (Subnetz)."
  }
}

# T-TF-09
run "all_servers_use_firewall_and_placement_group" {
  assert {
    condition = alltrue([
      for s in concat([hcloud_server.control_plane], hcloud_server.agent) :
      contains(s.firewall_ids, tonumber(hcloud_firewall.cluster.id)) && s.placement_group_id == tonumber(hcloud_placement_group.cluster.id)
    ])
    error_message = "Alle Server müssen an Firewall und Placement Group hängen."
  }
}
