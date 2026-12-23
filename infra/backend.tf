terraform {
  # Бакет создан в ../bootstrap (блок backend не принимает переменные).
  # Ключи — из AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY.
  backend "s3" {
    endpoints = {
      s3 = "https://storage.yandexcloud.net"
    }
    bucket = "diplom-tfstate-ydxk28"
    key    = "diplom/infra.tfstate"
    region = "ru-central1"

    # Блокировка state lock-файлом в том же бакете, без YDB.
    use_lockfile = true

    skip_region_validation      = true
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
  }
}
