#!/usr/bin/env python3
"""Phase 13 quick checks, round 2 (temporary)."""
import html, json, re, time, urllib.parse, urllib.request

IOS_UA = "DuoHome/1 CFNetwork/3826.500.111 Darwin/25.0.0"
SAFARI_UA = ("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1")

def get(url, ua=IOS_UA, accept="*/*"):
    req = urllib.request.Request(url, headers={"User-Agent": ua, "Accept": accept, "Accept-Language": "en-US"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()

def section(t): print("\n" + "#" * 8 + " " + t, flush=True)

def walk(o, path=""):
    if isinstance(o, dict):
        for k, v in o.items():
            yield from walk(v, f"{path}.{k}")
    elif isinstance(o, list):
        for i, v in enumerate(o):
            yield from walk(v, f"{path}[{i}]")
    else:
        yield path, o

def server_data(raw):
    m = re.search(r'<script type="application/json" id="serialized-server-data">(.*?)</script>', raw, flags=re.S)
    return json.loads(html.unescape(m.group(1))) if m else None

section("B2. Product page serialized-server-data: controller and Duo fields")
for name, tid in [("Asphalt Legends", 805603214), ("Balatro", 6502453075), ("Stardew Valley", 1406710800), ("Genshin Impact", 1517783697)]:
    st, body = get(f"https://apps.apple.com/us/app/id{tid}", accept="text/html")
    raw = body.decode("utf-8", "replace")
    data = server_data(raw)
    print(f"\n{name}: {st}, server data {'found' if data else 'missing'}")
    if not data: continue
    hits = [(p, v) for p, v in walk(data) if re.search(r"(?i)controller|duo|badge", p) or (isinstance(v, str) and re.search(r"(?i)controller|iphone duo", v) and len(v) < 200)]
    for p, v in hits[:25]:
        print(f"   {p[-140:]} = {str(v)[:120]}")

section("C2. Games page shelves: Great With Controllers / Great Games on iPhone Duo")
st, body = get("https://apps.apple.com/us/iphone/games", ua=SAFARI_UA, accept="text/html")
raw = body.decode("utf-8", "replace")
data = server_data(raw)
print("games page:", st, "server data", "found" if data else "missing")
if data:
    paths = [(p, v) for p, v in walk(data) if isinstance(v, str) and re.search(r"Great With Controllers|Great Games on iPhone Duo|Top Free Games", v)]
    for p, v in paths[:10]:
        print(f"   title at {p[-160:]} = {v[:80]}")
    # The shelf object around each title: show its keys, item count, first items and any URL.
    for p, v in paths[:4]:
        parts = re.findall(r"\.([^.\[]+)|\[(\d+)\]", p)
        node = data
        chain = []
        for key, idx in parts:
            node = node[key] if key else node[int(idx)]
            chain.append(node)
        for anc in reversed(chain[:-1]):
            if isinstance(anc, dict) and any(isinstance(x, list) and len(x) > 3 for x in anc.values()):
                print(f"\n   shelf for '{v[:40]}': keys {sorted(anc.keys())[:20]}")
                for k, x in anc.items():
                    if isinstance(x, list) and len(x) > 3:
                        print(f"     list '{k}': {len(x)} items; first item keys: {sorted(x[0].keys())[:15] if isinstance(x[0], dict) else x[0]}")
                        flat = json.dumps(x[0])[:600]
                        print(f"     first item: {flat}")
                urls = [(pp, vv) for pp, vv in walk(anc) if isinstance(vv, str) and ("apps.apple.com" in vv or vv.startswith("/us/") or "see-all" in vv.lower())]
                print(f"     urls: {urls[:6]}")
                break
    ids = re.findall(r'"adamId":"?(\d+)', html.unescape(raw))
    print("\n   adamIds on the page:", len(ids), len(set(ids)))
seeall = sorted(set(re.findall(r'href="(/us/[^"]*(?:see-all|room|collection|story)[^"]*)"', raw)))
print("   relative see-all/room/collection/story links:", seeall[:20])

section("D2. Steam GetItems with purchase options and categories")
inp = {"ids": [{"appid": a} for a in [1145360, 413150, 367520, 2379780]], "context": {"language": "english", "country_code": "US"},
       "data_request": {"include_basic_info": True, "include_reviews": True, "include_all_purchase_options": True,
                        "include_release": True, "include_assets": True, "include_tag_count": 5}}
st, body = get("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=" + urllib.parse.quote(json.dumps(inp)))
items = json.loads(body)["response"]["store_items"]
for it in items:
    print(f"{it.get('name')}: best_purchase_option={json.dumps(it.get('best_purchase_option'))[:260]}")
    print(f"   categories={json.dumps(it.get('categories'))[:300]}")
    print(f"   reviews={json.dumps((it.get('reviews') or {}).get('summary_filtered'))}; release={json.dumps(it.get('release'))[:160]}")
print("asset keys:", json.dumps(items[0].get("assets"))[:400])
