locals {
  nodes = {
    for name, vm in yandex_compute_instance.node : name => {
      role        = var.nodes[name].role
      zone        = var.nodes[name].zone
      public_ip   = vm.network_interface[0].nat_ip_address
      internal_ip = vm.network_interface[0].ip_address
    }
  }
  control_plane_ip = yandex_vpc_address.control_plane.external_ipv4_address[0].address
  ingress_ip       = yandex_vpc_address.ingress.external_ipv4_address[0].address
}

output "folder_id" {
  value = var.folder_id
}

output "nodes" {
  description = "Ноды и их адреса"
  value       = local.nodes
}

output "control_plane_public_ip" {
  description = "Адрес API (:6443) и SSH-бастиона"
  value       = local.control_plane_ip
}

output "ingress_ip" {
  description = "Адрес балансировщика: приложение и Grafana"
  value       = local.ingress_ip
}

output "app_url" {
  value = "http://${local.ingress_ip}/"
}

output "grafana_url" {
  value = "http://${local.ingress_ip}/grafana/"
}

# scripts/inventory.sh пишет это в ansible/inventory.yml
output "inventory" {
  description = "Инвентарь Ansible с фактическими адресами"
  value = templatefile("${path.module}/templates/inventory.yml.tftpl", {
    control_plane    = { for name, n in local.nodes : name => n if n.role == "control-plane" }
    workers          = { for name, n in local.nodes : name => n if n.role == "worker" }
    control_plane_ip = local.control_plane_ip
  })
}
