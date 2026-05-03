#!/usr/bin/env bash
# Facebook Marketplace search via curl + GraphQL
# Usage: ./fbmp_search.sh "search query" [max_price] [radius_km]
#
# SETUP: You need your Facebook cookies. To get them:
#   1. Open Facebook Marketplace in Chrome
#   2. Open DevTools -> Network tab
#   3. Search for something on Marketplace
#   4. Find the GraphQL request (look for "marketplace_search")
#   5. Right-click -> Copy as cURL
#   6. Extract your cookie header and paste it into ~/.fbmp_cookies
#      (just the cookie value, one line)
#
# The cookie file should contain just the raw cookie string, e.g.:
#   datr=xxx; sb=xxx; c_user=xxx; xs=xxx; fr=xxx; ...

set -euo pipefail

QUERY="${1:?Usage: $0 \"search query\" [max_price] [radius_km]}"
MAX_PRICE="${2:-}"
RADIUS_KM="${3:-40}"
COOKIE_FILE="$HOME/.fbmp_cookies"
RESULTS_DIR="/mnt/1tb-ssd/random/marketplacescan/results"

mkdir -p "$RESULTS_DIR"

if [[ ! -f "$COOKIE_FILE" ]]; then
    echo "ERROR: Cookie file not found at $COOKIE_FILE"
    echo "See header of this script for setup instructions."
    exit 1
fi

COOKIES=$(<"$COOKIE_FILE")

# Build price filter
PRICE_FILTER=""
if [[ -n "$MAX_PRICE" ]]; then
    PRICE_FILTER=",\"price_range\":{\"min\":0,\"max\":${MAX_PRICE}}"
fi

# Facebook Marketplace GraphQL search
# latitude/longitude for your area - default to approximate US center
# CUSTOMIZE THESE to your location:
LAT="${FBMP_LAT:-35.0}"
LNG="${FBMP_LNG:--97.0}"

VARIABLES=$(cat <<VAREOF
{
  "buyLocation": {
    "latitude": ${LAT},
    "longitude": ${LNG}
  },
  "contextual_data": null,
  "count": 24,
  "cursor": null,
  "params": {
    "bqf": {
      "callsite": "COMMERCE_MKTPLACE_WWW",
      "query": "${QUERY}"
    },
    "browse_request_params": {
      "commerce_enable_local_pickup": true,
      "commerce_enable_shipping": true,
      "commerce_search_and_rp_available": true,
      "commerce_search_and_rp_condition": null,
      "commerce_search_and_rp_ctime_days": null,
      "filter_location_latitude": ${LAT},
      "filter_location_longitude": ${LNG},
      "filter_radius_km": ${RADIUS_KM}
      ${PRICE_FILTER}
    }
  },
  "savedSearchID": null,
  "scale": 2,
  "shouldIncludePopularSearches": false,
  "topicPageParams": {
    "topicPageID": null
  }
}
VAREOF
)

SAFE_QUERY=$(echo "$QUERY" | tr ' ' '_' | tr -cd '[:alnum:]_-')
OUTFILE="${RESULTS_DIR}/fbmp_${SAFE_QUERY}_$(date +%s).json"

echo "[*] Searching Facebook Marketplace for: $QUERY"
echo "[*] Radius: ${RADIUS_KM}km, Max price: ${MAX_PRICE:-any}"

# The doc_id may change over time; this is a common one for marketplace search
curl -s 'https://www.facebook.com/api/graphql/' \
    -H 'accept: */*' \
    -H 'accept-language: en-US,en;q=0.9' \
    -H "cookie: ${COOKIES}" \
    -H 'content-type: application/x-www-form-urlencoded' \
    -H 'origin: https://www.facebook.com' \
    -H 'sec-fetch-dest: empty' \
    -H 'sec-fetch-mode: cors' \
    -H 'sec-fetch-site: same-origin' \
    -H 'user-agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36' \
    --data-urlencode "variables=${VARIABLES}" \
    --data-urlencode 'doc_id=7997834063559953' \
    -o "$OUTFILE" 2>/dev/null

if [[ ! -s "$OUTFILE" ]]; then
    echo "ERROR: Empty response. Your cookies may be expired."
    exit 1
fi

echo "[*] Raw response saved to: $OUTFILE"

# Parse and display results
python3 - "$OUTFILE" <<'PYEOF'
import json, sys

with open(sys.argv[1]) as f:
    data = json.load(f)

# Navigate the GraphQL response structure
try:
    edges = data["data"]["marketplace_search"]["feed_units"]["edges"]
except (KeyError, TypeError):
    # Try alternate response structure
    try:
        edges = data["data"]["viewer"]["marketplace_search_feed_units"]["edges"]
    except (KeyError, TypeError):
        print("Could not parse response. Structure may have changed.")
        print("Check the raw JSON file for details.")
        sys.exit(1)

items = []
for edge in edges:
    node = edge.get("node", {})
    listing = node.get("listing", node)

    title = listing.get("marketplace_listing_title", "")
    price_obj = listing.get("listing_price", {})
    price = price_obj.get("formatted_amount", price_obj.get("amount", "?"))
    location = listing.get("location", {}).get("reverse_geocode", {}).get("city", "?")
    listing_id = listing.get("id", "")

    if title:
        items.append({
            "id": listing_id,
            "title": title,
            "price": price,
            "location": location,
            "url": f"https://www.facebook.com/marketplace/item/{listing_id}/"
        })

# Save parsed items
parsed_file = sys.argv[1].replace(".json", "_parsed.json")
with open(parsed_file, "w") as f:
    json.dump(items, f, indent=2)

print(f"\nFound {len(items)} listings:\n")
for i, item in enumerate(items, 1):
    print(f"  {i:2d}. {item['price']:>10s}  {item['title'][:60]}")
    print(f"      {item['location']} | {item['url']}")

print(f"\nParsed results saved to: {parsed_file}")
PYEOF
