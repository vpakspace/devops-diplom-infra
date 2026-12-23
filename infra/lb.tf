###############################################################################
# Сетевой балансировщик: порт 80 → Traefik на worker'ах (hostPort 80)
###############################################################################

resource "yandex_lb_target_group" "workers" {
  name   = "diplom-workers"
  labels = local.labels

  dynamic "target" {
    for_each = { for name, vm in yandex_compute_instance.node : name => vm if var.nodes[name].role == "worker" }

    content {
      subnet_id = target.value.network_interface[0].subnet_id
      address   = target.value.network_interface[0].ip_address
    }
  }
}

resource "yandex_lb_network_load_balancer" "ingress" {
  name   = "diplom-ingress"
  labels = local.labels

  listener {
    name        = "http"
    port        = 80
    target_port = 80

    external_address_spec {
      address    = yandex_vpc_address.ingress.external_ipv4_address[0].address
      ip_version = "ipv4"
    }
  }

  attached_target_group {
    target_group_id = yandex_lb_target_group.workers.id

    healthcheck {
      name                = "tcp-80"
      interval            = 5
      timeout             = 2
      unhealthy_threshold = 3
      healthy_threshold   = 2

      tcp_options {
        port = 80
      }
    }
  }
}
