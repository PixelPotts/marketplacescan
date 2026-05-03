#!/usr/bin/env bash
# Facebook Marketplace search via curl + GraphQL
# Usage: ./fbmp_search.sh "search query" [max_price] [radius_km]
#
# FIRST RUN: ./setup_fb.sh   (one-time, captures your browser session)

set -euo pipefail

QUERY="${1:?Usage: $0 \"search query\" [max_price] [radius_km]}"
MAX_PRICE="${2:-}"
RADIUS_KM="${3:-40}"
CONFIG_DIR="$HOME/.config/marketplacescan"
CONFIG_FILE="$CONFIG_DIR/fb_config.json"
RESULTS_DIR="/mnt/1tb-ssd/random/marketplacescan/results"

mkdir -p "$RESULTS_DIR"

if [[ ! -f "$CONFIG_FILE" ]]; then
    echo "ERROR: No Facebook config found."
    echo "Run ./setup_fb.sh first to set up your session."
    exit 1
fi

echo "[*] Searching Facebook Marketplace for: $QUERY"
echo "[*] Radius: ${RADIUS_KM}km, Max price: ${MAX_PRICE:-any}"

python3 - "$QUERY" "$MAX_PRICE" "$RADIUS_KM" "$CONFIG_FILE" "$RESULTS_DIR" <<'PYEOF'
import json, sys, re, time
from urllib.request import Request, urlopen
from urllib.parse import urlencode, quote

query = sys.argv[1]
max_price = sys.argv[2]
radius_km = sys.argv[3]
config_file = sys.argv[4]
results_dir = sys.argv[5]

with open(config_file) as f:
    config = json.load(f)

cookies = config.get("cookies", "")
fb_dtsg = config.get("fb_dtsg", "")
doc_id = config.get("doc_id", "7997834063559953")
user_id = config.get("user_id", "0")
lsd = config.get("lsd", "")
jazoest = config.get("jazoest", "")
lat = config.get("latitude", 35.0)
lng = config.get("longitude", -97.0)

# Override location from env vars if set
import os
lat = float(os.environ.get("FBMP_LAT", lat))
lng = float(os.environ.get("FBMP_LNG", lng))

# Build the GraphQL variables
price_filter = ""
if max_price:
    price_filter = f',"price_range":{{"min":0,"max":{max_price}}}'

variables = json.dumps({
    "buyLocation": {"latitude": lat, "longitude": lng},
    "contextual_data": None,
    "count": 24,
    "cursor": None,
    "params": {
        "bqf": {
            "callsite": "COMMERCE_MKTPLACE_WWW",
            "query": query
        },
        "browse_request_params": {
            "commerce_enable_local_pickup": True,
            "commerce_enable_shipping": True,
            "commerce_search_and_rp_available": True,
            "commerce_search_and_rp_condition": None,
            "commerce_search_and_rp_ctime_days": None,
            "filter_location_latitude": lat,
            "filter_location_longitude": lng,
            "filter_radius_km": int(radius_km),
            **({"price_range": {"min": 0, "max": int(max_price)}} if max_price else {})
        }
    },
    "savedSearchID": None,
    "scale": 2,
    "shouldIncludePopularSearches": False,
    "topicPageParams": {"topicPageID": None}
})

# Build POST body with all required Facebook tokens
post_data = {
    "variables": variables,
    "doc_id": doc_id,
}
if fb_dtsg:
    post_data["fb_dtsg"] = fb_dtsg
if lsd:
    post_data["lsd"] = lsd
if jazoest:
    post_data["jazoest"] = jazoest
if user_id != "0":
    post_data["__user"] = user_id
post_data["__a"] = config.get("__a", "1")
if config.get("__req"):
    post_data["__req"] = config["__req"]
if config.get("__hs"):
    post_data["__hs"] = config["__hs"]
if config.get("__rev"):
    post_data["__rev"] = config["__rev"]
if config.get("__comet_req"):
    post_data["__comet_req"] = config["__comet_req"]
for spin in ["__spin_r", "__spin_b", "__spin_t"]:
    if config.get(spin):
        post_data[spin] = config[spin]

body = urlencode(post_data).encode()

# Build request with all captured headers
saved_headers = config.get("headers", {})
req_headers = {
    "accept": "*/*",
    "accept-language": "en-US,en;q=0.9",
    "content-type": "application/x-www-form-urlencoded",
    "cookie": cookies,
    "origin": "https://www.facebook.com",
    "referer": "https://www.facebook.com/marketplace/",
    "sec-fetch-dest": "empty",
    "sec-fetch-mode": "cors",
    "sec-fetch-site": "same-origin",
    "user-agent": saved_headers.get("user-agent",
        "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36"),
}
# Add any extra headers from the captured session
for k, v in saved_headers.items():
    if k not in req_headers and k not in ("host", "content-length", "cookie"):
        req_headers[k] = v

req = Request("https://www.facebook.com/api/graphql/", data=body, headers=req_headers, method="POST")

try:
    resp = urlopen(req, timeout=15)
    raw = resp.read().decode("utf-8", errors="replace")
except Exception as e:
    print(f"  ERROR: {e}")
    print("  Your cookies may be expired. Re-run ./setup_fb.sh")
    sys.exit(1)

safe_query = re.sub(r'[^a-zA-Z0-9_-]', '_', query)
outfile = f"{results_dir}/fbmp_{safe_query}_{int(time.time())}.json"

# Facebook sometimes prefixes response with "for (;;);" as anti-scraping
clean = raw
if clean.startswith("for (;;);"):
    clean = clean[len("for (;;);"):]

with open(outfile, "w") as f:
    f.write(clean)

# Parse response
try:
    data = json.loads(clean)
except json.JSONDecodeError:
    print(f"  ERROR: Invalid JSON response. Saved raw to: {outfile}")
    print(f"  First 200 chars: {raw[:200]}")
    if "login" in raw.lower() or "checkpoint" in raw.lower():
        print("  → Facebook is asking you to log in. Re-run ./setup_fb.sh")
    sys.exit(1)

# Check for errors
if "errors" in data:
    print(f"  ERROR from Facebook API:")
    for err in data["errors"][:3]:
        print(f"    {err.get('message', err)}")
    print(f"  Raw saved to: {outfile}")
    sys.exit(1)

# Navigate the GraphQL response — try multiple known paths
edges = None
for path_fn in [
    lambda d: d["data"]["marketplace_search"]["feed_units"]["edges"],
    lambda d: d["data"]["viewer"]["marketplace_search_feed_units"]["edges"],
    lambda d: d["data"]["marketplace_search"]["results"]["edges"],
    lambda d: d["data"]["node"]["marketplace_search"]["feed_units"]["edges"],
]:
    try:
        edges = path_fn(data)
        break
    except (KeyError, TypeError):
        continue

if edges is None:
    print("  Could not find listings in response. Structure may have changed.")
    print(f"  Raw saved to: {outfile}")
    # Show top-level keys for debugging
    if isinstance(data, dict):
        print(f"  Top keys: {list(data.keys())}")
        if "data" in data and isinstance(data["data"], dict):
            print(f"  data keys: {list(data['data'].keys())}")
    sys.exit(1)

items = []
for edge in edges:
    node = edge.get("node", {})
    listing = node.get("listing", node)

    title = listing.get("marketplace_listing_title", "")
    price_obj = listing.get("listing_price", {})
    price = price_obj.get("formatted_amount", price_obj.get("amount", "?"))
    location = listing.get("location", {})
    city = "?"
    if isinstance(location, dict):
        rg = location.get("reverse_geocode", {})
        city = rg.get("city", rg.get("city_page", {}).get("display_name", "?"))
    listing_id = listing.get("id", "")

    # Get image if available
    primary_photo = listing.get("primary_listing_photo", {})
    image_url = primary_photo.get("image", {}).get("uri", "") if isinstance(primary_photo, dict) else ""

    if title:
        items.append({
            "id": listing_id,
            "title": title,
            "price": price,
            "location": city,
            "image": image_url,
            "url": f"https://www.facebook.com/marketplace/item/{listing_id}/"
        })

parsed_file = outfile.replace(".json", "_parsed.json")
with open(parsed_file, "w") as f:
    json.dump(items, f, indent=2)

print(f"\n  Found {len(items)} listings:\n")
for i, item in enumerate(items, 1):
    print(f"  {i:2d}. {item['price']:>10s}  {item['title'][:60]}")
    print(f"      📍 {item['location']} | {item['url']}")

print(f"\n  Raw: {outfile}")
print(f"  Parsed: {parsed_file}")
PYEOF
