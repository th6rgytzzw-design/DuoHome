#!/usr/bin/env python3
"""Phase 13 quick checks, round 5 (temporary): exact shapes the app will parse."""
import html, json, re, urllib.parse, urllib.request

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


def section(t):
    print("\n" + "#" * 8 + " " + t, flush=True)


def script_body(raw):
    m = re.search(r'<script type="application/json" id="serialized-server-data">(.*?)</script>', raw, flags=re.S)
    return m.group(1) if m else None


def short(o, n=700):
    return json.dumps(o, ensure_ascii=False)[:n]


section("1. NVIDIA list: fields and steamUrl")
st, body = get("https://static.nvidiagrid.net/supported-public-game-list/locales/gfnpc-en-US.json")
lst = json.loads(body)
print(st, len(lst), "entries; keys:", sorted(lst[0].keys()))
steam = [e for e in lst if (e.get("store") or "").lower() == "steam"]
print("steam entries:", len(steam), "with steamUrl:", sum(1 for e in steam if e.get("steamUrl")))
for e in steam[:3]:
    print("  ", short(e, 400))
others = [e for e in lst if (e.get("store") or "").lower() != "steam"][:2]
for e in others:
    print("  non-steam:", short(e, 300))
stat = {}
for e in lst:
    stat[e.get("status")] = stat.get(e.get("status"), 0) + 1
print("statuses:", stat)
g = {}
for e in steam:
    for x in e.get("genres") or []:
        g[x] = g.get(x, 0) + 1
print("steam genres:", sorted(g.items(), key=lambda kv: -kv[1])[:40])

section("2. Games page: shelf titles, See All, lockup icon")
st, body = get("https://apps.apple.com/us/iphone/games", ua=SAFARI_UA, accept="text/html")
raw = body.decode("utf-8", "replace")
sb = script_body(raw)
print("script starts:", sb[:200].replace("\n", " "))
print("has &quot;:", "&quot;" in sb[:5000], " json.loads without unescape:", end=" ")
try:
    json.loads(sb); print("ok")
except Exception as ex:
    print("fails", str(ex)[:80])
data = json.loads(html.unescape(sb))
print("top keys:", sorted(data.keys()), "data[0] keys:", sorted(data["data"][0].keys()), "data[0].data keys:", sorted(data["data"][0]["data"].keys())[:20])
shelves = data["data"][0]["data"]["shelves"]
for s in shelves[2:4] + [x for x in shelves if "Duo" in json.dumps(x.get("header"))][:1]:
    print("header:", short(s.get("header"), 500))
    print("footerAction:", short(s.get("footerAction"), 300))
    print("id:", s.get("id"), "marker:", s.get("marker"))
    it = s["items"][0]
    print("lockup keys:", sorted(it.keys()))
    print("icon:", short(it.get("icon"), 500))
    print("subtitle/rating/ratingCount/offer:", it.get("subtitle"), it.get("rating"), it.get("ratingCount"),
          short(it.get("offerDisplayProperties") or it.get("buttonAction", {}).get("offerDisplayProperties"), 300))
    print("buttonAction keys:", sorted((it.get("buttonAction") or {}).keys()))
cb = [x for x in shelves if x.get("contentType") == "categoryBrick"]
if cb:
    print("category brick 0:", short(cb[0]["items"][0], 600))

section("3. Room page structure")
st, body = get("https://apps.apple.com/us/iphone/room/6756757320", ua=SAFARI_UA, accept="text/html")
raw = body.decode("utf-8", "replace")
data = json.loads(html.unescape(script_body(raw)))
d0 = data["data"][0]["data"]
print("room data keys:", sorted(d0.keys()))
for k, v in d0.items():
    if isinstance(v, list):
        print(f"  list {k}: {len(v)}; first keys {sorted(v[0].keys())[:20] if v and isinstance(v[0], dict) else v[:2]}")
if "shelves" in d0:
    for s in d0["shelves"][:4]:
        items = s.get("items") or []
        print("  shelf", s.get("contentType"), len(items), "first:", short(items[0], 200) if items else None)
print("title:", d0.get("title"), short(d0.get("pageMetrics"), 100))

section("4. Product page JSON: escaping, ribbon, description")
st, body = get("https://apps.apple.com/us/app/id805603214", accept="text/html")
raw = body.decode("utf-8", "replace")
sb = script_body(raw)
print("raw contains '\"key\":\"controller\"':", '"key":"controller"' in sb, "| with &quot;:", "&quot;key&quot;:&quot;controller&quot;" in sb,
      "| '\"type\":\"controllers\"':", '"type":"controllers"' in sb)
data = json.loads(html.unescape(sb))
sm = data["data"][0]["data"].get("shelfMapping", {})
print("shelfMapping keys:", sorted(sm.keys()))
rib = sm.get("informationRibbon", {}).get("items", [])
print("ribbon item 6:", short(rib[6] if len(rib) > 6 else rib, 500))
desc = sm.get("productDescription") or sm.get("description")
print("productDescription:", short(desc, 400))

section("5. iTunes lookup: several ids, an Arcade game")
st, body = get("https://itunes.apple.com/lookup?id=805603214,1098342019,1559490508,6502453075&country=us")
res = json.loads(body).get("results", [])
print(st, len(res), "results")
for r in res:
    print("  ", r.get("trackId"), r.get("trackName"), "price", r.get("price"), r.get("formattedPrice"), "genres", r.get("genres"),
          "kind", r.get("kind"), "rating", r.get("averageUserRating"), r.get("userRatingCount"), "size", r.get("fileSizeBytes"),
          "age", r.get("contentAdvisoryRating"), "shots", len(r.get("screenshotUrls") or []), "ipad", len(r.get("ipadScreenshotUrls") or []))
print("keys:", sorted(res[0].keys()) if res else None)

section("6. iTunes search restricted to games")
for q in ["racing", "zelda", "balatro"]:
    st, body = get("https://itunes.apple.com/search?" + urllib.parse.urlencode({"term": q, "entity": "software", "country": "us", "genreId": 6014, "limit": 200}))
    res = json.loads(body).get("results", [])
    gen = {}
    for r in res:
        gen[r.get("primaryGenreName")] = gen.get(r.get("primaryGenreName"), 0) + 1
    print(f"  {q}: {len(res)} results; primary genres {gen}")

section("7. Chart feed entry: images and category id")
st, body = get("https://itunes.apple.com/us/rss/toppaidapplications/limit=200/genre=6014/json")
e = json.loads(body)["feed"]["entry"][0]
print(short(e, 1500))

section("8. Steam featuredcategories item; tag list")
st, body = get("https://store.steampowered.com/api/featuredcategories?cc=us&l=english")
fc = json.loads(body)
print("specials item:", short(fc["specials"]["items"][0], 600))
print("new_releases item:", short(fc["new_releases"]["items"][0], 300))
st, body = get("https://api.steampowered.com/IStoreService/GetTagList/v1/?language=english")
print("GetTagList no key:", st, body[:300])
st, body = get("https://store.steampowered.com/search/results/?query&start=0&count=5&specials=1&infinite=1&cc=us&category1=998")
try:
    j = json.loads(body)
    print("search specials games only:", j.get("total_count"), re.findall(r'data-ds-appid="(\d+)"', j.get("results_html", ""))[:5])
    m = re.search(r'data-discount="(\d+)"', j.get("results_html", ""))
    print("  has data-discount attr:", bool(m))
except Exception as ex:
    print("search:", st, ex, body[:200])

section("9. Steam appdetails keys for the game page")
st, body = get("https://store.steampowered.com/api/appdetails?appids=367520&cc=us&l=english")
d = json.loads(body)["367520"]["data"]
print("keys:", sorted(d.keys()))
print("short_description:", d.get("short_description", "")[:200])
print("screenshot 0:", short((d.get("screenshots") or [{}])[0], 300))
print("genres:", d.get("genres"))
print("metacritic:", d.get("metacritic"), "release:", d.get("release_date"), "controller:", d.get("controller_support"))
