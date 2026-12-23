variable "cloud_id" {
  type        = string
  description = "Идентификатор облака"
}

variable "folder_id" {
  type        = string
  description = "Идентификатор каталога"
}

variable "prefix" {
  type        = string
  default     = "diplom"
  description = "Префикс имён сервисных аккаунтов, ключа, бакета и реестра"
}
