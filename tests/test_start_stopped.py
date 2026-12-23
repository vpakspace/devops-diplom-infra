"""Проверка скрипта запуска остановленных ВМ: python3 -m unittest discover -s tests"""
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "ansible" / "files"))

import start_stopped  # noqa: E402


def vm(name, status, project="diplom"):
    return {"id": f"id-{name}", "name": name, "status": status, "labels": {"project": project} if project else {}}


class FakeApi:
    """Подменяет HTTP: отдаёт токен и список ВМ по страницам, запоминает POST."""

    def __init__(self, *pages):
        self.pages = list(pages)
        self.started = []

    def __call__(self, url, method="GET", headers=None):
        if url == start_stopped.TOKEN_URL:
            assert headers == {"Metadata-Flavor": "Google"}
            return {"access_token": "t0ken"}
        assert headers == {"Authorization": "Bearer t0ken"}
        if method == "POST":
            self.started.append(url)
            return {}
        number = int(url.split("pageToken=")[1]) if "pageToken=" in url else 0
        page = {"instances": self.pages[number]}
        if number + 1 < len(self.pages):
            page["nextPageToken"] = str(number + 1)
        return page


class StartStoppedTest(unittest.TestCase):
    def test_starts_only_stopped_project_vms(self):
        api = FakeApi([vm("worker-1", "STOPPED"), vm("worker-2", "RUNNING"), vm("cp-1", "STARTING"),
                       vm("other", "STOPPED", project="lab"), vm("nolabel", "STOPPED", project=None)])
        self.assertEqual(start_stopped.run("folder", api), ["worker-1"])
        self.assertEqual(api.started, [f"{start_stopped.API}/id-worker-1:start"])

    def test_reads_all_pages(self):
        api = FakeApi([vm("worker-1", "STOPPED")], [vm("worker-2", "STOPPED")])
        self.assertEqual(start_stopped.run("folder", api), ["worker-1", "worker-2"])

    def test_one_failed_start_does_not_block_others(self):
        class Failing(FakeApi):
            def __call__(self, url, method="GET", headers=None):
                if method == "POST" and "worker-1" in url:
                    raise OSError("операция уже выполняется")
                return super().__call__(url, method, headers)

        api = Failing([vm("worker-1", "STOPPED"), vm("worker-2", "STOPPED")])
        with self.assertRaises(SystemExit):
            start_stopped.run("folder", api)
        self.assertEqual(api.started, [f"{start_stopped.API}/id-worker-2:start"])


if __name__ == "__main__":
    unittest.main()
