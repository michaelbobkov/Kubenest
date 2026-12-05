variable "cluster_name" {
  description = "Name des Clusters; Präfix für alle Ressourcen."
  type        = string
  default     = "project10"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.cluster_name))
    error_message = "cluster_name: 2-21 Zeichen, Kleinbuchstaben, Ziffern und '-', beginnt mit einem Buchstaben."
  }
}

variable "location" {
  description = "Hetzner-Standort (z. B. nbg1, fsn1, hel1)."
  type        = string
  default     = "nbg1"
}

variable "network_zone" {
  description = "Netzwerkzone passend zum Standort (eu-central für nbg1/fsn1/hel1)."
  type        = string
  default     = "eu-central"
}

variable "image" {
  description = "OS-Image für alle Server."
  type        = string
  default     = "ubuntu-24.04"
}

variable "control_plane_server_type" {
  description = "Servertyp der Control Plane."
  type        = string
  default     = "cx23"
}

variable "agent_server_type" {
  description = "Servertyp der Worker."
  type        = string
  default     = "cx23"
}

variable "agent_count" {
  description = "Anzahl der Worker-Nodes."
  type        = number
  default     = 2

  validation {
    condition     = var.agent_count >= 0 && var.agent_count <= 10 && floor(var.agent_count) == var.agent_count
    error_message = "agent_count muss eine ganze Zahl zwischen 0 und 10 sein."
  }
}

variable "admin_cidrs" {
  description = "CIDRs, aus denen SSH (22) und die Kube-API (6443) erreichbar sind, z. B. [\"203.0.113.5/32\"]."
  type        = list(string)

  validation {
    condition     = length(var.admin_cidrs) > 0 && alltrue([for c in var.admin_cidrs : can(cidrhost(c, 0))])
    error_message = "admin_cidrs muss mindestens einen gültigen CIDR enthalten."
  }

  validation {
    condition     = !anytrue([for c in var.admin_cidrs : contains(["0.0.0.0/0", "::/0"], c)])
    error_message = "admin_cidrs darf nicht 0.0.0.0/0 oder ::/0 enthalten (SSH/Kube-API nicht weltweit öffnen)."
  }

  # Auch /0 mit anderer Basisadresse oder Aufteilungen wie 0.0.0.0/1 + 128.0.0.0/1 ablehnen.
  validation {
    condition = alltrue([
      for c in var.admin_cidrs :
      try(tonumber(split("/", c)[1]) >= (strcontains(c, ":") ? 32 : 8), false)
    ])
    error_message = "admin_cidrs ist zu breit: mindestens /8 (IPv4) bzw. /32 (IPv6)."
  }
}

variable "ssh_public_key" {
  description = "Öffentlicher SSH-Key des Admins (ed25519 empfohlen)."
  type        = string

  validation {
    condition     = can(regex("^(ssh-ed25519|ecdsa-sha2-nistp(256|384|521)|ssh-rsa) [A-Za-z0-9+/]+={0,3}( [^\\n]*)?$", trimspace(var.ssh_public_key)))
    error_message = "ssh_public_key muss ein OpenSSH Public Key sein (ssh-ed25519, ecdsa-sha2-* oder ssh-rsa)."
  }
}

variable "admin_user" {
  description = "Admin-User, den cloud-init anlegt und mit dem Ansible sich verbindet."
  type        = string
  default     = "ops"

  validation {
    condition     = can(regex("^[a-z_][a-z0-9_-]{0,30}$", var.admin_user)) && var.admin_user != "root"
    error_message = "admin_user muss ein gültiger Linux-Username und nicht root sein."
  }
}

variable "network_cidr" {
  description = "CIDR des privaten Netzes."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.network_cidr, 0))
    error_message = "network_cidr muss ein gültiger CIDR sein."
  }
}

variable "subnet_cidr" {
  description = "CIDR des Subnetzes für die Nodes (innerhalb von network_cidr, /24)."
  type        = string
  default     = "10.0.1.0/24"

  validation {
    condition     = can(cidrhost(var.subnet_cidr, 0)) && endswith(var.subnet_cidr, "/24")
    error_message = "subnet_cidr muss ein gültiger /24-CIDR sein."
  }
}

variable "enable_protection" {
  description = "Delete-/Rebuild-Protection für die Control Plane."
  type        = bool
  default     = true
}

variable "labels" {
  description = "Zusätzliche Labels für alle Ressourcen."
  type        = map(string)
  default     = {}
}
