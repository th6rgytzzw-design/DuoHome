#!/usr/bin/env python3
"""Phase 13 quick checks, round 3 (temporary): the Games page's shelves."""
import html, json, re, urllib.request
SAFARI_UA = ("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1")
def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": SAFARI_UA, "Accept": "text/html", "Accept-Language": "en-US"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read().decode("utf-8", "replace")
def server_data(raw):
    m = re.search(r'<script type="application/json" id="serialized-server-data">(.*?)</script>', raw, flags=re.S)
    return json.loads(html.unescape(m.group(1)))
def title_of(shelf):
    h = shelf.get("header") or {}
    for k in ("title", "heading"):
        if isinstance(h.get(k), str): return h[k]
    return (shelf.get("impressionMetrics") or {}).get("fields", {}).get("name") or shelf.get("title") or "?"
for url in ["https://apps.apple.com/us/iphone/games", "https://apps.apple.com/us/iphone/arcade"]:
    data = server_data(get(url))
    shelves = data["data"][0]["data"]["shelves"]
    print(f"\n######## {url}: {len(shelves)} shelves")
    for i, s in enumerate(shelves):
        items = s.get("items") or []
        kinds = sorted({it.get("$kind") for it in items if isinstance(it, dict)})
        apps = [it for it in items if isinstance(it, dict) and it.get("adamId")]
        print(f"[{i}] {title_of(s)!r}: contentType={s.get('contentType')} items={len(items)} itemCount={s.get('itemCount')} kinds={kinds} apps={len(apps)}"
              f" seeAll={'yes' if s.get('footerAction') or (s.get('header') or {}).get('accessoryAction') else 'no'}")
        if re.search(r"Controller|Duo", title_of(s)):
            for it in apps[:30]:
                print(f"      {it.get('adamId')} {it.get('title')!r} bundle={it.get('bundleId')} rating={it.get('rating')}")
            acc = (s.get("header") or {}).get("accessoryAction") or s.get("footerAction")
            print("      see-all action:", json.dumps(acc)[:500])
