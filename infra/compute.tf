###############################################################################
# Виртуальные машины
###############################################################################

data "yandex_compute_image" "os" {
  family = var.image_family
}

resource "yandex_compute_instance" "node" {
  for_each = var.nodes

  name                      = each.key
  hostname                  = each.key
  description               = "Kubernetes ${each.value.role}"
  platform_id               = var.platform_id
  zone                      = each.value.zone
  allow_stopping_for_update = true

  # Только control plane: её таймер поднимает остановленные прерываемые worker'ы.
  service_account_id = each.value.role == "control-plane" ? var.node_operator_sa_id : null

  # По метке project скрипт запуска остановленных ВМ находит ноды диплома.
  labels = merge(local.labels, {
    role = each.value.role
  })

  resources {
    cores         = each.value.cores
    memory        = each.value.memory
    core_fraction = each.value.core_fraction
  }

  boot_disk {
    initialize_params {
      name     = "${each.key}-boot"
      image_id = data.yandex_compute_image.os.image_id
      size     = each.value.disk_size
      type     = each.value.disk_type
    }
  }

  scheduling_policy {
    preemptible = each.value.role == "worker" ? true : var.control_plane_preemptible
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.diplom[each.value.zone].id
    security_group_ids = [yandex_vpc_security_group.nodes.id]
    nat                = each.value.role == "control-plane"
    nat_ip_address     = each.value.role == "control-plane" ? yandex_vpc_address.control_plane.external_ipv4_address[0].address : null
  }

  metadata = {
    user-data = templatefile("${path.module}/templates/cloud-init.yaml.tftpl", {
      username       = "ansible"
      ssh_public_key = var.ssh_public_key
    })
    serial-port-enable = "1"
  }

  # Семейство образов обновляется еженедельно. Без этого очередной apply из CI
  # пересоздал бы все ноды вместе с кластером.
  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }
}
