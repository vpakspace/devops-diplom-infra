#!/usr/bin/env bash
# Инвентарь Ansible из terraform output. Использование: source scripts/env.sh && scripts/inventory.sh
set -euo pipefail
cd "$(dirname "$0")/.."
terraform -chdir=infra output -raw inventory > ansible/inventory.yml
# После пересоздания стенда на прежних адресах новые ключи хостов: старые записи мешали бы.
rm -f ~/.ssh/known_hosts_devops_diplom
echo "ansible/inventory.yml:"
grep -E '^\s+[a-z0-9-]+:$|ansible_host' ansible/inventory.yml
