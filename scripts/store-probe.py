#!/usr/bin/env python3
"""Phase 13 quick checks (temporary): what Apple's and Steam's public sources answer."""
import html, json, re, time, urllib.parse, urllib.request

IOS_UA = "DuoHome/1 CFNetwork/3826.500.111 Darwin/25.0.0"
SAFARI_UA = ("Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1")

def get(url, ua=IOS_UA, accept="*/*"):
    req = urllib.request.Request(url, headers={"User-Agent": ua, "Accept": accept, "Accept-Language": "en-US"})
    t = time.time()
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, r.read(), time.time() - t, dict(r.headers)
    except urllib.error.HTTPError as e:
        return e.code, e.read(), time.time() - t, dict(e.headers)
    except Exception as e:
        return "ERR " + str(e)[:120], b"", time.time() - t, {}

def section(title):
    print("\n" + "#" * 8 + " " + title, flush=True)

def text_of(body):
    s = body.decode("utf-8", "replace")
    s = re.sub(r"<script.*?</script>", " ", s, flags=re.S)
    s = re.sub(r"<style.*?</style>", " ", s, flags=re.S)
    s = re.sub(r"<[^>]+>", " ", s)
    return re.sub(r"\s+", " ", html.unescape(s))

def contexts(text, words, width=110, most=4):
    for w in words:
        hits = [m.start() for m in re.finditer(re.escape(w), text)]
        print(f"  '{w}': {len(hits)} hits")
        for h in hits[:most]:
            print("     …" + text[max(0, h - width):h + width] + "…")

# ---------------------------------------------------------------- Apple chart feed (old iTunes RSS)
section("A. Apple's old chart feed (itunes.apple.com/us/rss/...)")
genres = {"Games": 6014, "Action": 7001, "Racing": 7013, "Puzzle": 7012, "Role Playing": 7014}
for chart in ["topfreeapplications", "toppaidapplications", "topgrossingapplications", "newapplications", "newfreeapplications"]:
    for name, gid in genres.items():
        if chart != "topfreeapplications" and name not in ("Games", "Racing"):
            continue
        url = f"https://itunes.apple.com/us/rss/{chart}/limit=200/genre={gid}/json"
        st, body, dt, _ = get(url)
        try:
            entries = json.loads(body)["feed"].get("entry", [])
            if isinstance(entries, dict): entries = [entries]
            first = entries[0] if entries else {}
            sample = [e["im:name"]["label"] for e in entries[:3]]
            cat = first.get("category", {}).get("attributes", {}).get("label")
            ids = first.get("id", {}).get("attributes", {})
            print(f"{chart} {name}: {st}, {len(entries)} entries, {dt:.1f}s; first: {sample}; category={cat}; id={ids.get('im:id')} bundle={ids.get('im:bundleId')}")
            if chart == "topfreeapplications" and name == "Games":
                print("   keys of an entry:", sorted(first.keys()))
                print("   price:", first.get("im:price"), " releaseDate:", first.get("im:releaseDate", {}).get("label"))
        except Exception as e:
            print(f"{chart} {name}: {st}, {dt:.1f}s, not JSON ({e}); starts: {body[:160]!r}")

section("A2. Newer marketing-tools feed, for comparison")
st, body, dt, _ = get("https://rss.marketingtools.apple.com/api/v2/us/apps/top-free/25/apps.json")
try:
    res = json.loads(body)["feed"]["results"]
    print(f"{st}, {len(res)} results; first: {res[0].get('name')}; genres field: {res[0].get('genres')}")
except Exception as e:
    print(st, "not JSON", body[:160])

# ---------------------------------------------------------------- Product pages
section("B. App Store product pages: 'Controller' and 'iPhone Duo' wording")
games = ["Asphalt Legends", "Genshin Impact", "Call of Duty Warzone Mobile", "Dead Cells", "Stardew Valley", "Balatro"]
found = {}
for g in games:
    q = urllib.parse.urlencode({"term": g, "entity": "software", "country": "us", "limit": 1})
    st, body, dt, _ = get("https://itunes.apple.com/search?" + q)
    try:
        r = json.loads(body)["results"][0]
        found[g] = r["trackId"]
        print(f"lookup '{g}': {r['trackName']} id={r['trackId']} genres={r.get('genres')} "
              f"rating={r.get('averageUserRating')} ({r.get('userRatingCount')}) price={r.get('price')} "
              f"keys has 'features'={r.get('features')} supportedDevices={len(r.get('supportedDevices', []))}")
    except Exception as e:
        print(f"lookup '{g}': {st} {e}")
for g, tid in found.items():
    for ua_name, ua in [("app UA", IOS_UA), ("Safari UA", SAFARI_UA)]:
        st, body, dt, _ = get(f"https://apps.apple.com/us/app/id{tid}", ua=ua, accept="text/html")
        t = text_of(body)
        print(f"\n{g} ({ua_name}): {st}, {len(body)} bytes, {dt:.1f}s")
        if ua_name == "app UA" or g == "Asphalt Legends":
            contexts(t, ["Controller", "controller", "iPhone Duo", "Duo", "Made for"], most=3)
        raw = body.decode("utf-8", "replace")
        if g == "Asphalt Legends" and ua_name == "app UA":
            for pat in ["supportsGameController", "gameController", "isGameControllerSupported", "badge", "Controller Supported"]:
                i = raw.find(pat)
                print(f"   raw '{pat}': {'yes at ' + str(i) if i >= 0 else 'no'}" + (" … " + raw[max(0, i-150):i+200].replace(chr(10), ' ') if 0 <= i else ""))
            m = re.search(r'name="web-experience-app/config/environment" content="([^"]+)"', raw)
            print("   environment meta (holds an API token?):", "found" if m else "not found")
            if m:
                env = urllib.parse.unquote(m.group(1))
                tok = re.search(r'"token":"([^"]+)"', env)
                print("   token in it:", "yes, length " + str(len(tok.group(1))) if tok else "no")
            scripts = re.findall(r'<script[^>]*type="application/(?:ld\+)?json"[^>]*>', raw)
            print("   JSON script tags:", scripts[:5])
        if ua_name == "app UA":
            break

# ---------------------------------------------------------------- Apple's Games pages
section("C. Apple's games pages and collections")
for url in ["https://apps.apple.com/us/iphone/games", "https://apps.apple.com/us/charts/iphone/games-apps/6014",
            "https://apps.apple.com/us/genre/ios-games/id6014", "https://apps.apple.com/us/iphone/arcade"]:
    st, body, dt, _ = get(url, ua=SAFARI_UA, accept="text/html")
    raw = body.decode("utf-8", "replace")
    heads = [text_of(h.encode()).strip() for h in re.findall(r"<h[23][^>]*>.*?</h[23]>", raw, flags=re.S)]
    print(f"\n{url}: {st}, {len(body)} bytes; headings ({len(heads)}): {heads[:40]}")
    t = text_of(body)
    contexts(t, ["Controller", "controller", "Duo"], most=2)
    links = sorted(set(re.findall(r'https://apps\.apple\.com/us/(?:story|collection|room|charts)/[^"\s<>]+', raw)))
    print("   story/collection/room/chart links:", links[:15])

# ---------------------------------------------------------------- Steam
section("D. Steam public store endpoints")
apps = [1172470, 413150, 1145360, 367520, 2379780, 1086940]  # Apex, Stardew, Hades, Hollow Knight, Balatro, BG3
st, body, dt, h = get("https://store.steampowered.com/api/appdetails?appids=" + ",".join(map(str, apps)) + "&cc=us&filters=price_overview")
print(f"appdetails, {len(apps)} at once, price_overview only: {st}, {dt:.1f}s; {body[:400]!r}")
st, body, dt, h = get("https://store.steampowered.com/api/appdetails?appids=1145360&cc=us")
try:
    d = json.loads(body)["1145360"]["data"]
    print(f"appdetails one game (Hades): {st}, {dt:.1f}s; controller_support={d.get('controller_support')}; "
          f"categories={[c['description'] for c in d.get('categories', [])]}; genres={[g['description'] for g in d.get('genres', [])]}; "
          f"price={d.get('price_overview')}; release={d.get('release_date')}; screenshots={len(d.get('screenshots', []))}; header={d.get('header_image')}")
except Exception as e:
    print("appdetails one game:", st, e, body[:200])
st, body, dt, h = get("https://store.steampowered.com/appreviews/1145360?json=1&language=all&purchase_type=all&num_per_page=0")
try:
    print("appreviews (Hades):", st, f"{dt:.1f}s", json.loads(body).get("query_summary"))
except Exception as e:
    print("appreviews:", st, e, body[:200])
st, body, dt, h = get("https://store.steampowered.com/api/featuredcategories?cc=us&l=english")
try:
    fc = json.loads(body)
    for k, v in fc.items():
        if isinstance(v, dict) and "items" in v:
            print(f"featuredcategories.{k} ({v.get('name')}): {len(v['items'])} items; first: {[ (i.get('name'), i.get('discount_percent'), i.get('final_price')) for i in v['items'][:2]]}")
except Exception as e:
    print("featuredcategories:", st, e, body[:200])
inp = {"ids": [{"appid": a} for a in apps], "context": {"language": "english", "country_code": "US"},
       "data_request": {"include_basic_info": True, "include_reviews": True, "include_tag_count": 5,
                        "include_platforms": True, "include_release": True, "include_assets": True, "include_ratings": False}}
st, body, dt, h = get("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=" + urllib.parse.quote(json.dumps(inp)))
try:
    items = json.loads(body)["response"]["store_items"]
    print(f"IStoreBrowseService/GetItems, {len(apps)} at once, no key: {st}, {dt:.1f}s, {len(items)} items")
    it = items[0]
    print("   keys:", sorted(it.keys()))
    print("   name:", it.get("name"), "| best_purchase_option:", json.dumps(it.get("best_purchase_option"))[:300])
    print("   reviews:", json.dumps(it.get("reviews"))[:300])
    print("   platforms:", json.dumps(it.get("platforms"))[:300])
    print("   tags:", json.dumps(it.get("tags"))[:200], "| basic_info keys:", sorted((it.get("basic_info") or {}).keys()))
except Exception as e:
    print("GetItems:", st, e, body[:300])
st, body, dt, h = get("https://store.steampowered.com/search/results/?query&start=0&count=50&specials=1&infinite=1&cc=us")
try:
    j = json.loads(body)
    ids = re.findall(r'data-ds-appid="(\d+)"', j.get("results_html", ""))
    print(f"search/results specials infinite=1: {st}, {dt:.1f}s, total_count={j.get('total_count')}, appids on page={len(ids)}")
except Exception as e:
    print("search/results:", st, e, body[:200])

section("E. Steam rate: 40 quick appdetails calls")
codes = []
t0 = time.time()
for a in [570, 730, 440, 620, 220, 400, 1091500, 271590, 292030, 489830] * 4:
    st, body, dt, h = get(f"https://store.steampowered.com/api/appdetails?appids={a}&cc=us")
    codes.append(st)
print(f"statuses: {codes}; {time.time() - t0:.1f}s total")
codes = []
t0 = time.time()
for i in range(15):
    st, body, dt, h = get("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=" + urllib.parse.quote(json.dumps(inp)))
    codes.append(st)
print(f"GetItems x15 statuses: {codes}; {time.time() - t0:.1f}s total")
