"""Проверка скрипта запуска остановленных ВМ: python3 -m unittest discover -s tests"""
import io
import pathlib
import sys
import unittest
import urllib.parse
import urllib.request
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "ansible" / "files"))

import start_stopped  # noqa: E402


def vm(name, status, project="diplom"):
    return {"id": f"id-{name}", "name": name, "status": status, "labels": {"project": project} if project else {}}


class FakeApi:
    """Подменяет HTTP: отдаёт токен и список ВМ по страницам, запоминает POST."""

    def __init__(self, *pages):
        self.pages = list(pages)
        self.started = []
        self.calls = 0

    def __call__(self, url, method="GET", headers=None):
        self.calls += 1
        assert self.calls < 20, "слишком много запросов: похоже на зацикливание"
        if url == start_stopped.TOKEN_URL:
            assert headers == {"Metadata-Flavor": "Google"}
            return {"access_token": "t0ken"}
        assert headers == {"Authorization": "Bearer t0ken"}
        if method == "POST":
            self.started.append(url)
            return {}
        assert method == "GET"
        base, _, query = url.partition("?")
        params = urllib.parse.parse_qs(query)
        assert base == start_stopped.API and params["folderId"] == ["folder"], url
        # токен страницы со знаками, которые без кодирования в URL исказятся
        tokens = [""] + [f"p+{i}=/&" for i in range(1, len(self.pages))]
        number = tokens.index(params.get("pageToken", [""])[0])
        page = {"instances": self.pages[number]}
        if number + 1 < len(self.pages):
            page["nextPageToken"] = tokens[number + 1]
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


class RequestTest(unittest.TestCase):
    def test_post_is_sent_with_method_headers_and_empty_body(self):
        seen = []

        def urlopen(req, timeout):
            seen.append((req.full_url, req.get_method(), req.data, req.get_header("Authorization"), timeout))
            return io.BytesIO(b'{"id": "operation"}')

        with mock.patch.object(urllib.request, "urlopen", urlopen):
            answer = start_stopped.request("http://api/vm:start", method="POST",
                                           headers={"Authorization": "Bearer t"})
        self.assertEqual(answer, {"id": "operation"})
        self.assertEqual(seen, [("http://api/vm:start", "POST", b"", "Bearer t", 30)])


if __name__ == "__main__":
    unittest.main()
