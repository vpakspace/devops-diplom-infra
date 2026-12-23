variable "cloud_id" {
  type        = string
  description = "Идентификатор облака"
}

variable "folder_id" {
  type        = string
  description = "Идентификатор каталога"
}

variable "admin_cidr" {
  type        = string
  description = "Адрес управляющей машины (CIDR), с которого открыт SSH. Локально — local.auto.tfvars, в CI — секрет ADMIN_CIDR"
  sensitive   = true # не печатать в планах: логи публичного репозитория видны всем

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && try(tonumber(split("/", var.admin_cidr)[1]) >= 24, false)
    error_message = "Нужен корректный CIDR с маской /24 или уже: SSH не должен быть открыт широкой части интернета."
  }
}

variable "ssh_public_key" {
  type        = string
  description = "Открытый ключ пользователя ansible на всех нодах"
}

variable "node_operator_sa_id" {
  type        = string
  description = "Сервисный аккаунт control plane: таймер на ней запускает остановленные ВМ (bootstrap output operator_sa_id)"
}

variable "image_family" {
  type        = string
  default     = "ubuntu-2404-lts"
  description = "Семейство образа ВМ"
}

variable "platform_id" {
  type        = string
  default     = "standard-v3"
  description = "Платформа ВМ (Intel Ice Lake)"
}

variable "control_plane_preemptible" {
  type        = bool
  default     = false
  description = "Прерываемый control plane дешевле, но останавливается раз в сутки. Worker'ы прерываемые всегда"
}

# Подсеть на каждую зону. Подсети worker'ов ходят в интернет через NAT-шлюз:
# публичных адресов у них нет. У control plane свой статический адрес.
variable "subnets" {
  type = map(object({
    cidr = string
    nat  = bool
  }))
  default = {
    "ru-central1-a" = { cidr = "10.10.1.0/24", nat = false }
    "ru-central1-d" = { cidr = "10.10.2.0/24", nat = true }
    "ru-central1-e" = { cidr = "10.10.3.0/24", nat = true }
  }
}

# Квоты облака считаются на зону: в a — 8 vCPU и SSD 10 ГиБ, в d и e — по 2 «эффективных»
# vCPU (cores * core_fraction / 100) и HDD 20 ГиБ. Отсюда размещение и размеры дисков.
variable "nodes" {
  description = "Ноды кластера: ключ — имя ВМ, hostname и имя узла в Kubernetes"
  type = map(object({
    role          = string
    zone          = string
    cores         = number
    memory        = number
    core_fraction = number
    disk_size     = number
    disk_type     = string
  }))
  default = {
    "cp-1" = {
      role          = "control-plane"
      zone          = "ru-central1-a"
      cores         = 2
      memory        = 4
      core_fraction = 50
      disk_size     = 10
      disk_type     = "network-ssd"
    }
    "worker-1" = {
      role          = "worker"
      zone          = "ru-central1-d"
      cores         = 2
      memory        = 4
      core_fraction = 20
      disk_size     = 20
      disk_type     = "network-hdd"
    }
    "worker-2" = {
      role          = "worker"
      zone          = "ru-central1-e"
      cores         = 2
      memory        = 4
      core_fraction = 20
      disk_size     = 20
      disk_type     = "network-hdd"
    }
  }
}
