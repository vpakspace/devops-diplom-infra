terraform {
  required_version = "~> 1.12.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "~> 0.270"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.13"
    }
  }

  # Backend не задан намеренно: этот каталог сам создаёт бакет для state.
  # Его state остаётся локальным и в репозиторий не попадает.
}

# Bootstrap выполняется один раз вручную от имени владельца облака:
#   export YC_TOKEN=$(yc iam create-token)
# Дальше всё делают сервисные аккаунты с узкими ролями, созданные здесь.
provider "yandex" {
  cloud_id  = var.cloud_id
  folder_id = var.folder_id
  zone      = "ru-central1-a"
}
