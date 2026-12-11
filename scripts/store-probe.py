#!/usr/bin/env python3
"""Phase 13 quick checks, round 4 (temporary): can the full rooms be read?"""
import html, json, re, urllib.request
SAFARI_UA = ("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1")
def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": SAFARI_UA, "Accept": "text/html", "Accept-Language": "en-US"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.geturl(), r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, url, e.read().decode("utf-8", "replace")
print("######## rooms")
for room in ["6756757320", "6826108546"]:
    for url in [f"https://apps.apple.com/us/room/{room}", f"https://apps.apple.com/us/room/great-with-controllers/{room}",
                f"https://apps.apple.com/us/iphone/room/{room}"]:
        st, final, raw = get(url)
        m = re.search(r'<script type="application/json" id="serialized-server-data">(.*?)</script>', raw, flags=re.S)
        n = 0; title = None
        if m:
            data = json.loads(html.unescape(m.group(1)))
            blob = json.dumps(data)
            n = len(set(re.findall(r'"adamId": "(\d+)"', blob)))
            t = re.search(r'"title": "([^"]{3,60})"', blob); title = t.group(1) if t else None
        print(f"{url} -> {st} {final if final != url else ''} {len(raw)} bytes; server data {'yes' if m else 'no'}; distinct apps {n}; first title {title!r}")
