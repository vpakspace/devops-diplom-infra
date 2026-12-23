#!/usr/bin/env bash
# Проверка инфраструктуры после terraform apply.
# Использование: source scripts/env.sh && scripts/verify-infra.sh
# Код возврата 1, если хоть одна проверка не прошла.
set -uo pipefail
cd "$(dirname "$0")/../infra" || exit 1

fail=0
ok()  { printf 'OK    %s\n' "$*"; }
bad() { printf 'FAIL  %s\n' "$*"; fail=1; }
expect() { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: $2 (ожидалось $3)"; fi; }
json() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

folder=$(terraform output -raw folder_id) || { bad "terraform output"; exit 1; }
cp_ip=$(terraform output -raw control_plane_public_ip)
ingress_ip=$(terraform output -raw ingress_ip)
nodes=$(terraform output -json nodes)

yc_list() { yc "$@" --folder-id "$folder" --format json; }

expect "ВМ в статусе RUNNING" "$(yc_list compute instance list | json 'sum(i["status"]=="RUNNING" for i in d)')" 3
expect "зон с подсетями" "$(yc_list vpc subnet list | json 'len({s["zone_id"] for s in d})')" 3
expect "прерываемых ВМ" \
  "$(yc_list compute instance list | json 'sum(bool(i.get("scheduling_policy",{}).get("preemptible")) for i in d)')" 2
expect "ВМ с публичным адресом" \
  "$(yc_list compute instance list | json 'sum("one_to_one_nat" in i["network_interfaces"][0]["primary_v4_address"] for i in d)')" 1
expect "балансировщик" "$(yc_list load-balancer network-load-balancer list | json 'd[0]["status"] if d else "нет"')" ACTIVE

key="$HOME/.ssh/yc_devops_diplom"
ssh_opts=(-i "$key" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -o BatchMode=yes
  -o "UserKnownHostsFile=$HOME/.ssh/known_hosts_devops_diplom")
jump="ssh ${ssh_opts[*]} -W %h:%p ansible@$cp_ip"

while read -r name role public internal; do
  if [ "$role" = control-plane ]; then
    target=(ansible@"$public")
  else
    target=(-o "ProxyCommand=$jump" ansible@"$internal")
  fi
  # любой HTTP-ответ registry.k8s.io означает, что у ноды есть выход в интернет
  if ssh -n "${ssh_opts[@]}" "${target[@]}" 'curl -sS -o /dev/null --max-time 20 https://registry.k8s.io/v2/'; then
    ok "SSH и выход в интернет: $name"
  else
    bad "SSH или выход в интернет: $name"
  fi
done < <(printf '%s' "$nodes" |
  python3 -c 'import json,sys
for n, v in sorted(json.load(sys.stdin).items()):
    print(n, v["role"], v["public_ip"] or "-", v["internal_ip"])')

printf '\nAPI: https://%s:6443   ingress: http://%s/\n' "$cp_ip" "$ingress_ip"
exit $fail
