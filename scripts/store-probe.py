#!/usr/bin/env python3
"""Phase 13 quick checks, round 7 (temporary): Steam's Top Sellers through its search page."""
import json, re, urllib.request

IOS_UA = "DuoHome/1 CFNetwork/3826.500.111 Darwin/25.0.0"


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": IOS_UA, "Accept": "application/json", "Accept-Language": "en-US"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


for page in range(2):
    url = ("https://store.steampowered.com/search/results/?query&start=%d&count=100"
           "&filter=topsellers&infinite=1&category1=998&cc=us&l=english" % (page * 100))
    st, body = get(url)
    try:
        j = json.loads(body)
        html = j.get("results_html", "")
        single = re.findall(r'data-ds-appid="(\d+)"', html)
        names = re.findall(r'<span class="title">([^<]+)</span>', html)
        print(f"page {page}: {st}, total_count={j.get('total_count')}, single-app ids={len(single)}; first: {list(zip(single[:6], names[:6]))}")
    except Exception as ex:
        print(f"page {page}: {st} {ex} {body[:200]!r}")

lst = json.loads(get("https://static.nvidiagrid.net/supported-public-game-list/locales/gfnpc-en-US.json")[1])
gfn = set()
for e in lst:
    m = re.search(r"/app/(\d+)", e.get("steamUrl") or "")
    if m and (e.get("status") or "") == "AVAILABLE":
        gfn.add(m.group(1))
st, body = get("https://store.steampowered.com/search/results/?query&start=0&count=100&filter=topsellers&infinite=1&category1=998&cc=us&l=english")
ids = re.findall(r'data-ds-appid="(\d+)"', json.loads(body).get("results_html", ""))
print("top 100 sellers on GeForce NOW:", sum(1 for i in ids if i in gfn))
