locals {
  # Формат авторизованного ключа, который понимают провайдер, yc CLI и docker login (json_key).
  sa_keys = {
    for name, key in {
      terraform = yandex_iam_service_account_key.terraform
      ci        = yandex_iam_service_account_key.ci
      } : name => jsonencode({
        id                 = key.id
        service_account_id = key.service_account_id
        created_at         = key.created_at
        key_algorithm      = key.key_algorithm
        public_key         = key.public_key
        private_key        = key.private_key
    })
  }
}

output "bucket_name" {
  description = "Бакет для state основной конфигурации (вписывается в infra/backend.tf)"
  value       = yandex_storage_bucket.tfstate.bucket
}

output "operator_sa_id" {
  description = "ID аккаунта diplom-operator (вписывается в infra/terraform.tfvars)"
  value       = yandex_iam_service_account.operator.id
}

output "registry_id" {
  description = "ID Container Registry"
  value       = yandex_container_registry.diplom.id
}

output "sa_keys" {
  description = "Авторизованные ключи сервисных аккаунтов"
  value       = local.sa_keys
  sensitive   = true
}

output "tfstate_access_key" {
  value     = yandex_iam_service_account_static_access_key.tfstate.access_key
  sensitive = true
}

output "tfstate_secret_key" {
  value     = yandex_iam_service_account_static_access_key.tfstate.secret_key
  sensitive = true
}
