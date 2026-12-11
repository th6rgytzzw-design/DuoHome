#!/usr/bin/env python3
"""Phase 13 quick checks, round 6 (temporary): cheaper controller checks and batch sizes."""
import json, re, time, urllib.parse, urllib.request

IOS_UA = "DuoHome/1 CFNetwork/3826.500.111 Darwin/25.0.0"


def get(url, headers=None):
    h = {"User-Agent": IOS_UA, "Accept": "*/*", "Accept-Language": "en-US"}
    h.update(headers or {})
    req = urllib.request.Request(url, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read(), dict(r.headers)
    except urllib.error.HTTPError as e:
        return e.code, e.read(), dict(e.headers)


def section(t):
    print("\n" + "#" * 8 + " " + t, flush=True)


section("1. Product pages: where the controller marks sit, and the rendered ribbon")
for name, tid in [("Asphalt", 805603214), ("Balatro", 6502453075), ("Stardew", 1406710800), ("Genshin", 1517783697)]:
    st, body, hd = get(f"https://apps.apple.com/us/app/id{tid}", {"Accept": "text/html"})
    raw = body.decode("utf-8", "replace")
    script = raw.find('id="serialized-server-data"')
    k = raw.find('"key":"controller"')
    t = raw.find('"type":"controllers"')
    print(f"{name}: {len(raw)} bytes; script at {script}; key:controller at {k}; type:controllers at {t}")
    for word in [">Controller<", ">Language<", ">Size<", ">Age Rating<", ">Developer<", "gamecontroller"]:
        i = raw.find(word)
        print(f"   {word!r} first at {i}" + (f": …{raw[max(0, i - 160):i + 60]}…".replace("\n", " ") if 0 <= i < script and word in ('>Controller<', '>Language<') else ""))
st, body, hd = get("https://apps.apple.com/us/app/id805603214", {"Accept": "text/html", "Range": "bytes=0-199999"})
print("Range request:", st, len(body), "Content-Range:", hd.get("Content-Range"), "Content-Length:", hd.get("Content-Length"))

section("2. Steam GetItems batch sizes")
lst = json.loads(get("https://static.nvidiagrid.net/supported-public-game-list/locales/gfnpc-en-US.json")[1])
ids = []
for e in lst:
    m = re.search(r"/app/(\d+)", e.get("steamUrl") or "")
    if m and int(m.group(1)) not in ids:
        ids.append(int(m.group(1)))
print("steam app ids in NVIDIA's list:", len(ids))
for n in [50, 100, 200, 400]:
    inp = {"ids": [{"appid": a} for a in ids[:n]], "context": {"language": "english", "country_code": "US"},
           "data_request": {"include_basic_info": True, "include_reviews": True, "include_release": True,
                            "include_assets": True, "include_tag_count": 8, "include_all_purchase_options": False}}
    url = "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=" + urllib.parse.quote(json.dumps(inp))
    t0 = time.time()
    st, body, hd = get(url)
    try:
        items = json.loads(body)["response"].get("store_items", [])
        ok = sum(1 for i in items if i.get("success") == 1)
        free = sum(1 for i in items if i.get("is_free"))
        nobpo = sum(1 for i in items if not i.get("best_purchase_option") and not i.get("is_free"))
        print(f"  {n} ids (url {len(url)} chars): {st}, {time.time() - t0:.1f}s, {len(items)} items, success {ok}, free {free}, no price and not free {nobpo}, {len(body)} bytes")
        if n == 50:
            odd = [i for i in items if not i.get("best_purchase_option") and not i.get("is_free")][:3]
            for i in odd:
                print("     no price:", i.get("appid"), i.get("name"), i.get("success"), json.dumps(i.get("release"))[:120])
            print("     sample item:", json.dumps(items[1])[:900])
    except Exception as ex:
        print(f"  {n} ids: {st} {ex} {body[:200]}")

section("3. iTunes lookup with many ids")
feed = json.loads(get("https://itunes.apple.com/us/rss/topfreeapplications/limit=200/genre=6014/json")[1])["feed"]["entry"]
tids = [e["id"]["attributes"]["im:id"] for e in feed]
for n in [50, 100]:
    st, body, hd = get("https://itunes.apple.com/lookup?country=us&id=" + ",".join(tids[:n]))
    res = json.loads(body).get("results", [])
    print(f"  {n} ids: {st}, {len(res)} results, {len(body)} bytes")
print("  first feed entry id attrs:", feed[0]["id"]["attributes"], "category:", feed[0]["category"]["attributes"])
