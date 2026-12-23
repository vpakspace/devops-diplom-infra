locals {
  # Единая метка проекта: по ней ресурсы видно в консоли и в биллинге,
  # а таймер на control plane по метке project находит свои ВМ.
  labels = {
    project = "diplom"
  }
}
