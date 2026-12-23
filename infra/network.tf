###############################################################################
# Сеть: подсети в трёх зонах, выход worker'ов через NAT-шлюз
###############################################################################

resource "yandex_vpc_network" "diplom" {
  name        = "diplom"
  labels      = local.labels
  description = "Дипломный кластер Kubernetes"
}

resource "yandex_vpc_gateway" "nat" {
  name   = "diplom-nat"
  labels = local.labels
  shared_egress_gateway {}
}

resource "yandex_vpc_route_table" "nat" {
  name       = "diplom-nat"
  labels     = local.labels
  network_id = yandex_vpc_network.diplom.id

  static_route {
    destination_prefix = "0.0.0.0/0"
    gateway_id         = yandex_vpc_gateway.nat.id
  }
}

resource "yandex_vpc_subnet" "diplom" {
  for_each = var.subnets

  name           = "diplom-${trimprefix(each.key, "ru-central1-")}"
  labels         = local.labels
  zone           = each.key
  network_id     = yandex_vpc_network.diplom.id
  v4_cidr_blocks = [each.value.cidr]
  route_table_id = each.value.nat ? yandex_vpc_route_table.nat.id : null
}

# Статический адрес control plane: переживает остановку ВМ, ссылки и kubeconfig не меняются.
# На нём же порт 80 — приложение и Grafana (Traefik).
resource "yandex_vpc_address" "control_plane" {
  name   = "diplom-control-plane"
  labels = local.labels

  external_ipv4_address {
    zone_id = "ru-central1-a"
  }
}

###############################################################################
# Группа безопасности нод
#
# SSH — только с машины администратора. API (6443) открыт в интернет: у раннеров
# GitHub Actions нет постоянных адресов, доступ защищён сертификатами и токенами.
# Порт 80 открыт в интернет: приложение и Grafana.
###############################################################################

resource "yandex_vpc_security_group" "nodes" {
  name        = "diplom-nodes"
  labels      = local.labels
  description = "SSH с машины администратора, API, HTTP; внутри группы всё"
  network_id  = yandex_vpc_network.diplom.id

  ingress {
    protocol       = "TCP"
    description    = "SSH с машины администратора"
    v4_cidr_blocks = [var.admin_cidr]
    port           = 22
  }

  ingress {
    protocol       = "TCP"
    description    = "kube-apiserver: kubectl и GitHub Actions"
    v4_cidr_blocks = ["0.0.0.0/0"]
    port           = 6443
  }

  ingress {
    protocol       = "TCP"
    description    = "HTTP: приложение и Grafana через Traefik"
    v4_cidr_blocks = ["0.0.0.0/0"]
    port           = 80
  }

  ingress {
    protocol          = "ANY"
    description       = "Любой трафик между нодами кластера"
    predefined_target = "self_security_group"
    from_port         = 0
    to_port           = 65535
  }

  egress {
    protocol       = "ANY"
    description    = "Исходящий трафик: пакеты и образы"
    v4_cidr_blocks = ["0.0.0.0/0"]
    from_port      = 0
    to_port        = 65535
  }
}
