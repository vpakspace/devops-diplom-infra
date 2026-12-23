#!/usr/bin/env bash
# Добавляет кластер диплома в ~/.kube/config контекстом "diplom", остальные контексты
# сохраняются. Предыдущий файл копируется в ~/.kube/config.bak-<время>.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."

src=ansible/kubeconfig
dst="$HOME/.kube/config"
[ -s "$src" ] || { echo "нет $src — сначала ansible-playbook site.yml" >&2; exit 1; }

mkdir -p "$HOME/.kube"
new=$(mktemp)
merged=$(mktemp)
trap 'rm -f "$new" "$merged"' EXIT

# Свои имена кластера, пользователя и контекста, чтобы не пересечься с другими.
sed -e 's/kubernetes-admin@diplom/diplom/g' -e 's/kubernetes-admin/diplom-admin/g' "$src" > "$new"

if [ -s "$dst" ]; then
  cp "$dst" "$dst.bak-$(date +%Y%m%d-%H%M%S)"
  # записи прошлого стенда удаляются, иначе при слиянии победили бы они
  kubectl --kubeconfig "$dst" config delete-context diplom >/dev/null 2>&1 || true
  kubectl --kubeconfig "$dst" config delete-cluster diplom >/dev/null 2>&1 || true
  kubectl --kubeconfig "$dst" config delete-user diplom-admin >/dev/null 2>&1 || true
  KUBECONFIG="$dst:$new" kubectl config view --flatten > "$merged"
else
  cp "$new" "$merged"
fi
install -m 600 "$merged" "$dst"
kubectl config use-context diplom
kubectl config get-contexts
