# Дипломный проект DevOps в Yandex Cloud

Задание: [netology-code/devops-diplom-yandexcloud](https://github.com/netology-code/devops-diplom-yandexcloud).

Кластер Kubernetes из трёх ВМ, развёрнутый Terraform и Ansible, мониторинг kube-prometheus, тестовое
приложение на nginx и CI/CD в GitHub Actions.

## Что проверять

| Что | Где |
|---|---|
| Тестовое приложение | <http://89.169.133.214/> |
| Grafana | <http://89.169.133.214/grafana/>: логин `viewer` (только просмотр), пароль в комментарии к сдаче |
| Docker-образ | `cr.yandex/crpnfbpfueh722h37u8m/diplom-app:v1.0.2`, скачивается без авторизации |
| Инфраструктура и Ansible | этот репозиторий |
| Приложение, Dockerfile, CI/CD | [devops-diplom-app](https://github.com/vpakspace/devops-diplom-app) |
| Конфигурация кластера | [devops-diplom-k8s](https://github.com/vpakspace/devops-diplom-k8s) |
| Pull request с планом Terraform | [#1](https://github.com/vpakspace/devops-diplom-infra/pull/1) |
| Пайплайны | [terraform](https://github.com/vpakspace/devops-diplom-infra/actions/workflows/terraform.yml), [ci приложения](https://github.com/vpakspace/devops-diplom-app/actions/workflows/ci.yml) |

**Если на дашбордах Grafana нет данных,** подождите несколько минут и обновите страницу. Так бывает сразу после
остановки `worker-2`: на ней работает единственный под Prometheus. Облако само останавливает прерываемые ВМ не реже
раза в сутки, а таймер проверяет их раз в 5 минут и запускает снова ([подробнее](#прерываемые-вм)).

## Схема

```mermaid
flowchart LR
  user([Пользователь]) -- "HTTP :80" --> cp
  gha([GitHub Actions]) -- "kubectl :6443" --> cp
  gha -- "push образа" --> cr
  gha -- "terraform" --> s3
  subgraph vpc["Yandex Cloud, VPC diplom"]
    cp["cp-1, зона a<br/>control plane и Traefik<br/>статический адрес"]
    w1["worker-1, зона d<br/>прерываемая ВМ"]
    w2["worker-2, зона e<br/>прерываемая ВМ"]
    nat["NAT-шлюз"]
    cp --- w1
    cp --- w2
    w1 --> nat
    w2 --> nat
  end
  nat -- "pull образов" --> cr
  cr[("Container Registry")]
  s3[("Object Storage:<br/>state и lock-файл")]
```

## Соответствие заданию

| Требование | Как сделано | Подтверждение |
|---|---|---|
| Сервисный аккаунт Terraform без прав суперпользователя | `diplom-terraform`: пять сервисных ролей на каталог, без `admin` и `editor` | [bootstrap/main.tf](bootstrap/main.tf) |
| S3 backend, бакет создаётся Terraform | бакет с версиями и шифрованием KMS, блокировка lock-файлом | [bootstrap/main.tf](bootstrap/main.tf), [infra/backend.tf](infra/backend.tf) |
| Бакет и основная инфраструктура в разных папках | `bootstrap/` и `infra/` | |
| VPC с подсетями в разных зонах | `ru-central1-a`, `-d`, `-e` | [infra/network.tf](infra/network.tf) |
| `destroy` и `apply` без ручных действий | 11 удалено, затем 11 создано пайплайном | [destroy](logs/11_destroy.log), [apply](logs/12_ci_apply_from_scratch.log) |
| Минимальные ВМ, прерываемые worker'ы | 2 vCPU с долей 20-50 %, 4 ГБ | [infra/variables.tf](infra/variables.tf) |
| Самостоятельная установка Kubernetes через Ansible | kubeadm 1.37.4, containerd 2.4.3, flannel | [ansible/](ansible), [лог](logs/13_ansible_from_scratch.log) |
| Доступ в `~/.kube/config`, поды без ошибок | контекст `diplom` | [scripts/kubeconfig.sh](scripts/kubeconfig.sh), [проверка кластера](https://github.com/vpakspace/devops-diplom-k8s/blob/main/logs/02_verify.log) |
| Приложение с Dockerfile и образ в реестре | nginx, Yandex Container Registry | [devops-diplom-app](https://github.com/vpakspace/devops-diplom-app) |
| Prometheus, Grafana, Alertmanager, node_exporter | kube-prometheus 0.19 | [devops-diplom-k8s](https://github.com/vpakspace/devops-diplom-k8s) |
| Terraform применяется на любой коммит в `main` | GitHub Actions | [workflow](.github/workflows/terraform.yml), скриншоты ниже |
| HTTP на порту 80 для Grafana и приложения | Traefik, `/grafana/` и `/` | ссылки выше |
| Дашборды Kubernetes в Grafana | дашборды kube-prometheus с данными кластера | [скриншоты](https://github.com/vpakspace/devops-diplom-k8s#дашборды) |
| Коммит собирает образ, тег деплоит | GitHub Actions | [ci.yml](https://github.com/vpakspace/devops-diplom-app/blob/main/.github/workflows/ci.yml) |

## Состав репозитория

```text
bootstrap/   сервисные аккаунты, ключи, бакет для state, Container Registry (применяется один раз)
infra/       сеть, ВМ, security group, статический адрес
ansible/     установка Kubernetes (kubeadm, containerd, flannel) и таймер запуска остановленных ВМ
scripts/     инвентарь, kubeconfig, секреты CI, проверка инфраструктуры
tests/       тесты скрипта запуска ВМ
.github/     пайплайн Terraform
logs/        логи запусков
img/         скриншоты
```

## 1. Сервисные аккаунты и backend (`bootstrap/`)

| Аккаунт | Роли | Для чего |
|---|---|---|
| `diplom-terraform` | на каталог `compute.editor`, `vpc.privateAdmin`, `vpc.publicAdmin`, `vpc.securityGroups.admin`, `vpc.gateways.editor`; `iam.serviceAccounts.user` только на `diplom-operator` | провайдер основной конфигурации |
| `diplom-tfstate` | `storage.editor` только на бакет state, `kms.keys.encrypterDecrypter` на его ключ | S3 backend |
| `diplom-bucket-admin` | `storage.admin`, `kms.keys.encrypterDecrypter` | создание и настройка бакета |
| `diplom-ci` | `container-registry.images.pusher` на реестр | отправка образов |
| `diplom-operator` | `compute.operator` | подключён к `cp-1`: таймер запускает остановленные прерываемые ВМ |

Реестр открыт на скачивание всем (`system:allUsers`): приложение не секретное, и нодам не нужен
`imagePullSecret`. State самой `bootstrap/` хранится локально и в git не попадает: в нём закрытые ключи.

## 2. Инфраструктура (`infra/`)

| ВМ | Зона и подсеть | vCPU | RAM | Диск | Прерываемая | Публичный адрес |
|---|---|---|---|---|---|---|
| `cp-1` | `a`, 10.10.1.0/24 | 2 × 50 % | 4 ГБ | 10 ГБ SSD | нет | статический |
| `worker-1` | `d`, 10.10.2.0/24 | 2 × 20 % | 4 ГБ | 20 ГБ HDD | да | нет |
| `worker-2` | `e`, 10.10.3.0/24 | 2 × 20 % | 4 ГБ | 20 ГБ HDD | да | нет |

Worker'ы выходят в интернет через NAT-шлюз. Security group:

| Порт | Откуда | Зачем |
|---|---|---|
| 22 | только адрес администратора | SSH и Ansible |
| 6443 | отовсюду | `kubectl` и GitHub Actions |
| 80 | отовсюду | приложение и Grafana |
| любые | внутри группы | трафик кластера |

## 3. Пайплайн Terraform

[terraform.yml](.github/workflows/terraform.yml): тесты скриптов, `fmt`, `init`, `validate`, `plan`. В pull request план
публикуется комментарием, на любой коммит в `main` выполняется `apply`. Ключи лежат в секретах GitHub,
адрес администратора помечен `sensitive` и в логах не печатается.

Pull request с планом:

![Pull request](img/01_pr_top.png)

![План в комментарии](img/02_pr_plan.png)

Запуски пайплайна и `apply` после слияния:

![Список запусков](img/03_actions_terraform.png)

![Apply после merge](img/04_run_apply.png)

Создание стенда с нуля тем же пайплайном (`Plan: 11 to add`, [лог](logs/12_ci_apply_from_scratch.log)):

![Apply с нуля](img/05_run_from_scratch.png)

## 4. Kubernetes (`ansible/`)

[site.yml](ansible/site.yml) состоит из пяти plays:

1. все ноды: модули ядра, sysctl, containerd с systemd cgroup driver, kubelet и kubeadm закреплённых версий;
2. control plane: правило iptables, закрывающее подам metadata-сервис, `kubeadm init` с публичным адресом
   в SAN сертификата, flannel, `kubeconfig`;
3. worker'ы: `kubeadm join`, метка `node-role.kubernetes.io/worker`;
4. проверка: все ноды `Ready`, системные поды запущены;
5. control plane: таймер запуска остановленных ВМ (см. ниже).

Если `init` или `join` падает, нода сбрасывается (`kubeadm reset`), и повторный запуск начинает заново.
Токен join в лог не выводится.

```text
NAME       STATUS   ROLES           VERSION   OS-IMAGE             CONTAINER-RUNTIME
cp-1       Ready    control-plane   v1.37.4   Ubuntu 24.04.5 LTS   containerd://2.4.3
worker-1   Ready    worker          v1.37.4   Ubuntu 24.04.5 LTS   containerd://2.4.3
worker-2   Ready    worker          v1.37.4   Ubuntu 24.04.5 LTS   containerd://2.4.3
```

Kubernetes 1.37, а не 1.38: в таблице совместимости kube-prometheus 0.19 версии 1.38 нет.

## Развернуть с нуля

Нужны Terraform 1.12, `yc` CLI, ansible-core 2.20, `kubectl`, Helm, `gh` и SSH-ключ `~/.ssh/yc_devops_diplom`.
Открытый ключ указывается в `infra/terraform.tfvars`, адрес администратора в `infra/local.auto.tfvars`
(`admin_cidr = "x.x.x.x/32"`, файл не коммитится).

```bash
# 1. Один раз: сервисные аккаунты, бакет, реестр
cd bootstrap && export YC_TOKEN=$(yc iam create-token)
terraform init && terraform apply
cd .. && scripts/export-secrets.sh          # ключи в ~/.yc/diplom
# Из terraform output перенести bucket_name в infra/backend.tf, а operator_sa_id в infra/terraform.tfvars
# (там же ID облака и каталога и открытый ключ SSH) и закоммитить: CI берёт их из репозитория.
scripts/ci-secrets.sh                        # секреты GitHub Actions

# 2. Инфраструктура
source scripts/env.sh
terraform -chdir=infra init                  # нужен и тогда, когда apply делает CI
terraform -chdir=infra apply                 # или коммит в main, или Run workflow

# 3. Kubernetes
scripts/inventory.sh
(cd ansible && ansible-playbook site.yml)
scripts/kubeconfig.sh && scripts/verify-infra.sh

# 4. Мониторинг, Traefik, права деплоера (репозиторий devops-diplom-k8s)
(cd ../k8s && ./deploy.sh && scripts/ci-kubeconfig.sh)
scripts/ci-secrets.sh                        # новые kubeconfig и адрес

# 5. Релиз приложения (репозиторий devops-diplom-app), тег — следующий по номеру
(cd ../app && git tag v1.0.3 && git push origin v1.0.3)
```

Здесь репозитории склонированы рядом в каталоги `infra`, `k8s` и `app`. Если стенд перед этим удаляли по
разделу «Стоимость и удаление», сначала включить пайплайн: `gh workflow enable terraform`. CI не видит
`local.auto.tfvars`: после смены адреса администратора нужно снова запустить `scripts/ci-secrets.sh`.

Эта последовательность (без шага 1) пройдена на итоговой конфигурации после `terraform destroy`, когда в
каталоге облака не осталось ни ВМ, ни сетей. Дважды понадобилось вмешаться:

- новый статический адрес не отвечал с машины администратора ни по одному соединению, хотя ВМ загрузилась и
  слушала SSH. Помогла замена адреса ([лог](logs/14_replace_address.log)):
  `yc compute instance remove-one-to-one-nat --name cp-1 --network-interface-index 0`, затем
  `terraform -chdir=infra apply -replace=yandex_vpc_address.control_plane`;
- на шаге 4 `deploy.sh` один раз оборвался на `etcdserver: request timed out`: пока загружался образ Traefik,
  запись на диск control plane задержалась на 13 с (`slow fdatasync` в логе etcd). Повторный запуск прошёл.

После этого прогона правило для metadata перенесено в начало настройки control plane (накатано на стенд
`ansible-playbook site.yml --tags start-stopped`). Позже тем же способом добавлено правило в `OUTPUT`: первое
правило не касалось подов с `hostNetwork`.

## Прерываемые ВМ

Облако останавливает прерываемые worker'ы не позже чем через сутки. Запускает их таймер systemd на `cp-1`
(сама она не прерываемая): раз в 5 минут [start_stopped.py](ansible/files/start_stopped.py) берёт из
metadata-сервиса токен аккаунта `diplom-operator`, находит остановленные ВМ с меткой `project=diplom` и
запускает их. Ключей на ноде нет.

Токен нужен только таймеру, а на той же ВМ стоит открытый в интернет Traefik, поэтому доступ к metadata-сервису
ограничен двумя правилами iptables. Правило в `PREROUTING` закрывает обычные поды. Правило в `OUTPUT` разрешает
новые соединения из сети самой ноды только `root` и пользователю таймера `diplom-timer`: непривилегированные процессы
и поды с `hostNetwork` (например `node-exporter`) токен не получают. Процессы `root` на ноде, включая системные поды
flannel, kube-proxy и control plane, доступ сохраняют ([проверка](logs/18_metadata_access.log)).

Проверено на итоговой конфигурации. После перезагрузки `cp-1` правила и таймер встали сами, приложение и Grafana
ответили через 195 с ([лог](logs/17_reboot_cp.log)). Затем `worker-2` остановили командой `yc`: таймер запустил её,
примерно через две минуты после остановки нода вернулась в `Ready` ([лог](logs/16_timer_restart.log)). Пока ноды не
было, 2 из 10 замеров приложения и Grafana не получили ответ 200. На `worker-2` работает единственный под
Prometheus, поэтому мониторинг не отвечал, пока нода и под не поднялись; после этого проверки `k8s/verify.sh`
снова прошли все.

Выключатель на `cp-1`: `sudo systemctl disable --now diplom-start-stopped.timer`. Его стоит выключить и на время
`apply`, который меняет параметры ВМ с остановкой, иначе таймер может запустить ВМ раньше времени.

## Решения и ограничения

- **Без сетевого балансировщика.** Сначала порт 80 шёл через NLB на worker'ы. После пересоздания стенда
  часть внешних соединений с его адресом не устанавливалась: пакеты не доходили до нод, а адрес самой
  ВМ в те же минуты отвечал на все запросы ([замеры](logs/09_nlb_diagnostics.log)). Причину внутри
  платформы установить не удалось. Теперь порт 80 принимает Traefik на control plane. Это дешевле,
  но вход и управление кластером живут на одной ВМ.
- **Control plane не прерываемый**, чтобы API и вход были доступны во время проверки. Переключается
  переменной `control_plane_preemptible`.
- **Запуск остановленных ВМ таймером на `cp-1`, а не расписанием GitHub Actions**: за первые два часа
  после появления workflow по расписанию не прошло ни одного запуска.
- **Только HTTP.** Домена нет, задание требует порт 80. Пароли Grafana идут по незашифрованному
  соединению, поэтому для проверки заведена отдельная учётная запись только на просмотр.
- **API на 6443 открыт в интернет**: у раннеров GitHub нет постоянных адресов. Доступ защищён
  сертификатами и токенами, CI приложения ходит с правами только на свой namespace.
- **История метрик не переживает переезд пода**: Prometheus и Grafana пишут в `emptyDir`.
- **flannel не применяет NetworkPolicy**: политики из kube-prometheus в кластере есть, но не действуют.

## Стоимость и удаление

Стенд стоит около 5,2 ₽ в час (расчёт по прайсу на 23.12.2026). Удаление:

```bash
gh workflow disable terraform                 # иначе следующий коммит создаст стенд заново
source scripts/env.sh && terraform -chdir=infra destroy

# bootstrap удаляется под своей учётной записью, а не под diplom-terraform из env.sh.
# Перед этим удалить образы из реестра; версии state в бакете удалятся сами.
unset YC_SERVICE_ACCOUNT_KEY_FILE && export YC_TOKEN=$(yc iam create-token)
terraform -chdir=bootstrap destroy
```

## Логи

| Файл | Что в нём |
|---|---|
| [01_bootstrap_apply.log](logs/01_bootstrap_apply.log), [02_infra_apply.log](logs/02_infra_apply.log) | первое создание |
| [03_verify_infra.log](logs/03_verify_infra.log) | проверка инфраструктуры |
| [04_ansible_site.log](logs/04_ansible_site.log) | первая установка Kubernetes |
| [kubeadm-init.log](logs/kubeadm-init.log) | `kubeadm init` последней установки |
| [05_ci_apply_pr1.log](logs/05_ci_apply_pr1.log) | `apply` после слияния pull request |
| [06_destroy.log](logs/06_destroy.log), [07_ci_apply_from_scratch.log](logs/07_ci_apply_from_scratch.log) | первое пересоздание, ещё с балансировщиком |
| [08_replace_ingress_ip.log](logs/08_replace_ingress_ip.log), [09_nlb_diagnostics.log](logs/09_nlb_diagnostics.log), [10_ci_apply_no_nlb.log](logs/10_ci_apply_no_nlb.log) | разбор проблемы с NLB и его удаление |
| [11_destroy.log](logs/11_destroy.log), [12_ci_apply_from_scratch.log](logs/12_ci_apply_from_scratch.log) | пересоздание на итоговой конфигурации |
| [13_ansible_from_scratch.log](logs/13_ansible_from_scratch.log), [15_verify_from_scratch.log](logs/15_verify_from_scratch.log) | Kubernetes и проверка на новых ВМ |
| [14_replace_address.log](logs/14_replace_address.log) | замена неотвечающего адреса |
| [16_timer_restart.log](logs/16_timer_restart.log) | запуск остановленной ВМ таймером |
| [17_reboot_cp.log](logs/17_reboot_cp.log) | перезагрузка control plane |
| [18_metadata_access.log](logs/18_metadata_access.log) | кому на control plane доступен metadata-сервис |

Первые логи снимались до того, как роли аккаунтов были сокращены: действующий список в разделе 1.
