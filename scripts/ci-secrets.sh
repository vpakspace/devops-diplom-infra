#!/usr/bin/env bash
# Прописывает секреты и переменные GitHub Actions обоих репозиториев.
# Запускать после bootstrap и после каждого пересоздания стенда: меняются адреса и CA кластера.
# Значения передаются через stdin и не попадают ни в аргументы команд, ни в репозиторий.
set -euo pipefail
cd "$(dirname "$0")/.."

owner="${GITHUB_OWNER:-vpakspace}"
infra_repo="$owner/devops-diplom-infra"
app_repo="$owner/devops-diplom-app"
sec="${DIPLOM_SECRETS:-$HOME/.yc/diplom}"
# shellcheck disable=SC1091
. "$sec/s3.env"

gh secret set YC_SA_KEY -R "$infra_repo" < "$sec/terraform-sa-key.json"
printf '%s' "$AWS_ACCESS_KEY_ID" | gh secret set TF_STATE_ACCESS_KEY -R "$infra_repo"
printf '%s' "$AWS_SECRET_ACCESS_KEY" | gh secret set TF_STATE_SECRET_KEY -R "$infra_repo"
sed -n 's/^admin_cidr *= *"\(.*\)"/\1/p' infra/local.auto.tfvars | tr -d '\n' |
  gh secret set ADMIN_CIDR -R "$infra_repo"

gh secret set YC_CI_KEY -R "$app_repo" < "$sec/ci-sa-key.json"
if [ -s "$sec/ci-kubeconfig" ]; then
  gh secret set KUBE_CONFIG -R "$app_repo" < "$sec/ci-kubeconfig"
else
  echo "нет $sec/ci-kubeconfig (k8s/scripts/ci-kubeconfig.sh) — секрет KUBE_CONFIG не обновлён" >&2
fi

gh variable set YC_REGISTRY_ID -R "$app_repo" -b "$(terraform -chdir=bootstrap output -raw registry_id)"
ingress_ip=$(terraform -chdir=infra output -raw ingress_ip 2>/dev/null || true)
# При пустом state terraform output -raw пишет предупреждение в stdout с кодом 0.
[[ "$ingress_ip" =~ ^[0-9]+(\.[0-9]+){3}$ ]] && gh variable set INGRESS_IP -R "$app_repo" -b "$ingress_ip"

gh secret list -R "$infra_repo"
gh secret list -R "$app_repo"
gh variable list -R "$app_repo"
