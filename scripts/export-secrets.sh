#!/usr/bin/env bash
# Выгружает ключи из state bootstrap в каталог вне репозитория (по умолчанию ~/.yc/diplom).
# Запускать после terraform apply в bootstrap/.
set -euo pipefail
umask 077

cd "$(dirname "$0")/../bootstrap"
dir="${DIPLOM_SECRETS:-$HOME/.yc/diplom}"
mkdir -p "$dir"

for sa in terraform ci operator; do
  terraform output -json sa_keys |
    python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$sa" > "$dir/$sa-sa-key.json"
done

{
  printf 'export AWS_ACCESS_KEY_ID=%q\n' "$(terraform output -raw tfstate_access_key)"
  printf 'export AWS_SECRET_ACCESS_KEY=%q\n' "$(terraform output -raw tfstate_secret_key)"
} > "$dir/s3.env"

ls -l "$dir"
