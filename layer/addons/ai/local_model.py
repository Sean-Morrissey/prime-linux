"""Loopback inference only. Ignore proxy settings and refuse redirects."""
import json
import re
import urllib.request


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def endpoint(url):
    match = re.fullmatch(r"http://(?:localhost|127\.0\.0\.1):([1-9][0-9]{0,4})/v1/?", url)
    if not match or int(match[1]) > 65535:
        raise ValueError("Choose a local model in Settings.")
    return "http://127.0.0.1:" + match[1] + "/v1"


def request(url, body=None):
    dest = endpoint(url) + ("/models" if body is None else "/chat/completions")
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(dest, data=data, headers={"Content-Type": "application/json"})
    return urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect()).open(
        req, timeout=2 if body is None else 180)


def models(url):
    with request(url) as response:
        data = json.loads(response.read(256 * 1024))
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        return []
    return [m["id"] for m in data["data"] if isinstance(m, dict) and
            isinstance(m.get("id"), str) and re.fullmatch(r"[\w./:-]{1,180}", m["id"])]
