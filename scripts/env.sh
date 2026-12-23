# shellcheck shell=bash
# Окружение для локальной работы с infra/:  source scripts/env.sh
# Ключи берутся из ~/.yc/diplom (их туда кладёт scripts/export-secrets.sh).
_dir="${DIPLOM_SECRETS:-$HOME/.yc/diplom}"
export YC_SERVICE_ACCOUNT_KEY_FILE="$_dir/terraform-sa-key.json"
# shellcheck disable=SC1091
. "$_dir/s3.env"
export YC_CLI_INITIALIZATION_SILENCE=true
unset _dir
