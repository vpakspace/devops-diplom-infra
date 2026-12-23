#!/usr/bin/env python3
"""Запускает остановленные ВМ проекта: start_stopped.py ID_КАТАЛОГА

Токен берётся из metadata-сервиса самой ВМ (к ней подключён сервисный аккаунт
diplom-operator с ролью compute.operator), поэтому ключей на ноде нет.
"""
import json
import sys
import urllib.request

TOKEN_URL = "http://169.254.169.254/computeMetadata/v1/instance/service-accounts/default/token"
API = "https://compute.api.cloud.yandex.net/compute/v1/instances"
PROJECT = "diplom"


def request(url, method="GET", headers=None):
    body = b"" if method == "POST" else None
    req = urllib.request.Request(url, data=body, headers=headers or {}, method=method)
    with urllib.request.urlopen(req, timeout=30) as response:
        return json.load(response)


def instances(folder_id, auth, call):
    page_token = ""
    while True:
        url = f"{API}?folderId={folder_id}&pageSize=100"
        if page_token:
            url += f"&pageToken={page_token}"
        page = call(url, headers=auth)
        yield from page.get("instances", [])
        page_token = page.get("nextPageToken")
        if not page_token:
            return


def run(folder_id, call=request):
    """Возвращает имена запущенных ВМ; если какую-то запустить не удалось — SystemExit."""
    token = call(TOKEN_URL, headers={"Metadata-Flavor": "Google"})["access_token"]
    auth = {"Authorization": f"Bearer {token}"}
    started, failed = [], []
    for vm in instances(folder_id, auth, call):
        if vm.get("labels", {}).get("project") != PROJECT or vm.get("status") != "STOPPED":
            continue
        print(f"запускаю {vm['name']}", flush=True)
        try:
            call(f"{API}/{vm['id']}:start", method="POST", headers=auth)
            started.append(vm["name"])
        except OSError as error:  # HTTPError и URLError — его наследники
            failed.append(f"{vm['name']}: {error}")
    if failed:
        raise SystemExit("не запустились: " + "; ".join(failed))
    return started


if __name__ == "__main__":
    run(sys.argv[1])
