###############################################################################
# Сервисные аккаунты
#
# Ни у одного нет admin или editor: каждому — только то, что нужно для его работы.
###############################################################################

locals {
  # Провайдер основной конфигурации: ВМ, сеть, NAT-шлюз, адреса, SG.
  terraform_roles = [
    "compute.editor",
    "vpc.privateAdmin",
    "vpc.publicAdmin",
    "vpc.securityGroups.admin",
    "vpc.gateways.editor",
  ]
}

resource "yandex_iam_service_account" "terraform" {
  name        = "${var.prefix}-terraform"
  description = "Terraform: основная инфраструктура диплома"
}

resource "yandex_resourcemanager_folder_iam_member" "terraform" {
  for_each = toset(local.terraform_roles)

  folder_id = var.folder_id
  role      = each.value
  member    = "serviceAccount:${yandex_iam_service_account.terraform.id}"
}

# Backend S3: только объекты своего бакета (state и lock-файл). Роль выдаётся на бакет,
# а не на каталог: ключ этого аккаунта лежит в секретах GitHub.
resource "yandex_iam_service_account" "tfstate" {
  name        = "${var.prefix}-tfstate"
  description = "Backend S3: чтение и запись state"
}

# Настройка бакета (версионирование, шифрование) требует storage.admin,
# поэтому отдельный аккаунт: его ключ используется только здесь.
resource "yandex_iam_service_account" "bucket_admin" {
  name        = "${var.prefix}-bucket-admin"
  description = "Создание и настройка бакета со state (только bootstrap)"
}

resource "yandex_resourcemanager_folder_iam_member" "bucket_admin" {
  folder_id = var.folder_id
  role      = "storage.admin"
  member    = "serviceAccount:${yandex_iam_service_account.bucket_admin.id}"
}

# CI приложения: только push образов в реестр диплома.
resource "yandex_iam_service_account" "ci" {
  name        = "${var.prefix}-ci"
  description = "GitHub Actions приложения: push образов"
}

# Перезапуск остановленных прерываемых ВМ: таймер на control plane и GitHub Actions.
resource "yandex_iam_service_account" "operator" {
  name        = "${var.prefix}-operator"
  description = "Запуск остановленных прерываемых ВМ"
}

# Чтобы Terraform мог подключить этот аккаунт к control plane. Роль выдана на сам
# аккаунт, а не на каталог.
resource "yandex_iam_service_account_iam_member" "terraform_uses_operator" {
  service_account_id = yandex_iam_service_account.operator.id
  role               = "iam.serviceAccounts.user"
  member             = "serviceAccount:${yandex_iam_service_account.terraform.id}"
}

resource "yandex_resourcemanager_folder_iam_member" "operator" {
  folder_id = var.folder_id
  role      = "compute.operator"
  member    = "serviceAccount:${yandex_iam_service_account.operator.id}"
}

###############################################################################
# Ключи
###############################################################################

resource "yandex_iam_service_account_static_access_key" "tfstate" {
  service_account_id = yandex_iam_service_account.tfstate.id
  description        = "Backend S3"
}

resource "yandex_iam_service_account_static_access_key" "bucket_admin" {
  service_account_id = yandex_iam_service_account.bucket_admin.id
  description        = "Настройка бакета со state"
}

resource "yandex_iam_service_account_key" "terraform" {
  service_account_id = yandex_iam_service_account.terraform.id
  description        = "Провайдер Terraform (локально и в GitHub Actions)"
}

resource "yandex_iam_service_account_key" "ci" {
  service_account_id = yandex_iam_service_account.ci.id
  description        = "docker login в cr.yandex из GitHub Actions"
}

###############################################################################
# Бакет для state основной конфигурации
###############################################################################

resource "yandex_kms_symmetric_key" "tfstate" {
  name              = "${var.prefix}-tfstate"
  description       = "Шифрование бакета со state"
  default_algorithm = "AES_256"
  rotation_period   = "8760h"
}

resource "yandex_kms_symmetric_key_iam_member" "tfstate" {
  for_each = {
    tfstate      = yandex_iam_service_account.tfstate.id
    bucket_admin = yandex_iam_service_account.bucket_admin.id
  }

  symmetric_key_id = yandex_kms_symmetric_key.tfstate.id
  role             = "kms.keys.encrypterDecrypter"
  member           = "serviceAccount:${each.value}"
}

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

# Роли применяются асинхронно: без паузы первый запрос ключом SA получает AccessDenied.
resource "time_sleep" "iam" {
  create_duration = "30s"

  depends_on = [
    yandex_resourcemanager_folder_iam_member.bucket_admin,
    yandex_kms_symmetric_key_iam_member.tfstate,
  ]
}

resource "yandex_storage_bucket" "tfstate" {
  access_key = yandex_iam_service_account_static_access_key.bucket_admin.access_key
  secret_key = yandex_iam_service_account_static_access_key.bucket_admin.secret_key

  bucket   = "${var.prefix}-tfstate-${random_string.suffix.result}"
  max_size = 1073741824 # 1 ГБ: state занимает килобайты

  # Иначе destroy bootstrap потребовал бы вручную удалять все версии state.
  force_destroy = true

  versioning {
    enabled = true
  }

  server_side_encryption_configuration {
    rule {
      apply_server_side_encryption_by_default {
        kms_master_key_id = yandex_kms_symmetric_key.tfstate.id
        sse_algorithm     = "aws:kms"
      }
    }
  }

  depends_on = [time_sleep.iam]
}

resource "yandex_storage_bucket_iam_binding" "tfstate" {
  bucket  = yandex_storage_bucket.tfstate.bucket
  role    = "storage.editor"
  members = ["serviceAccount:${yandex_iam_service_account.tfstate.id}"]
}

###############################################################################
# Container Registry
#
# Реестр живёт в bootstrap: образы переживают destroy/apply основной инфраструктуры.
###############################################################################

resource "yandex_container_registry" "diplom" {
  name = var.prefix
}

# Тестовое приложение не секретно: ноды кластера тянут образ без imagePullSecret.
resource "yandex_container_registry_iam_binding" "puller" {
  registry_id = yandex_container_registry.diplom.id
  role        = "container-registry.images.puller"
  members     = ["system:allUsers"]
}

resource "yandex_container_registry_iam_binding" "pusher" {
  registry_id = yandex_container_registry.diplom.id
  role        = "container-registry.images.pusher"
  members     = ["serviceAccount:${yandex_iam_service_account.ci.id}"]
}
