terraform {
  required_version = "~> 1.12.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "~> 0.270"
    }
  }
}

# Аутентификация ключом сервисного аккаунта diplom-terraform через переменную
# YC_SERVICE_ACCOUNT_KEY_FILE: локально её задаёт scripts/env.sh, в CI — пайплайн.
provider "yandex" {
  cloud_id  = var.cloud_id
  folder_id = var.folder_id
  zone      = "ru-central1-a"
}
