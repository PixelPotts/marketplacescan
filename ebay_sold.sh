#!/usr/bin/env bash
# Check eBay sold/completed listings for an item
# Usage: ./ebay_sold.sh "search query" [condition]
# condition: "used" or "new" (optional, default: all)
#
# No auth needed - uses python requests with session cookies

set -euo pipefail

QUERY="${1:?Usage: $0 \"search query\" [condition]}"
CONDITION="${2:-}"
RESULTS_DIR="/mnt/1tb-ssd/random/marketplacescan/results"

mkdir -p "$RESULTS_DIR"

echo "[*] Checking eBay sold prices for: $QUERY"
echo "[*] Condition: ${CONDITION:-any}"

python3 - "$QUERY" "$CONDITION" "$RESULTS_DIR" <<'PYEOF'
import re, sys, json, time
from urllib.request import Request, urlopen, build_opener, HTTPCookieProcessor
from urllib.parse import quote_plus
from http.cookiejar import CookieJar

query = sys.argv[1]
condition = sys.argv[2]
results_dir = sys.argv[3]

safe_query = re.sub(r'[^a-zA-Z0-9_-]', '_', query)
timestamp = int(time.time())
outfile_base = f"{results_dir}/ebay_{safe_query}_{timestamp}"

# Build URL
encoded = quote_plus(query)
url = f"https://www.ebay.com/sch/i.html?_nkw={encoded}&LH_Sold=1&LH_Complete=1&_sop=13&rt=nc"
if condition.lower() == "new":
    url += "&LH_ItemCondition=1000"
elif condition.lower() == "used":
    url += "&LH_ItemCondition=3000"

headers = {
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
    'Accept-Encoding': 'identity',
    'Cache-Control': 'max-age=0',
    'Sec-CH-UA': '"Chromium";v="125", "Not.A/Brand";v="24"',
    'Sec-CH-UA-Mobile': '?0',
    'Sec-CH-UA-Platform': '"Linux"',
    'Sec-Fetch-Dest': 'document',
    'Sec-Fetch-Mode': 'navigate',
    'Sec-Fetch-Site': 'none',
    'Sec-Fetch-User': '?1',
    'Upgrade-Insecure-Requests': '1',
    'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36',
}

cj = CookieJar()
opener = build_opener(HTTPCookieProcessor(cj))

# Get cookies from homepage first
try:
    req0 = Request("https://www.ebay.com/", headers=headers)
    opener.open(req0, timeout=10).read()
except Exception:
    pass

time.sleep(0.3)

# Search
req = Request(url, headers=headers)
try:
    resp = opener.open(req, timeout=15)
    html = resp.read().decode('utf-8', errors='replace')
except Exception as e:
    print(f"  ERROR: {e}")
    sys.exit(1)

with open(f"{outfile_base}.html", "w") as f:
    f.write(html)

if "Access Denied" in html[:500]:
    print("  eBay blocked request. Try playwright version.")
    sys.exit(1)

# eBay 2024+ uses s-card components:
#   Title: <span class="su-styled-text primary default">TITLE</span>
#   Price: <span class="...s-card__price">$XX.XX</span>
#   Date:  <span class="su-styled-text positive default">Sold  May 3, 2026</span>
#   Link:  <a class="s-card__link image-treatment" href=URL ...>
#   ListingID: data-listingid=XXXXX on the <li>

titles = re.findall(r'<span class="su-styled-text primary default">([^<]+)</span>', html)
prices_raw = re.findall(r'class="[^"]*s-card__price[^"]*">([^<]+)</span>', html)
dates = re.findall(r'<span class="su-styled-text positive default">([^<]+)</span>', html)
# Links: href may or may not be quoted
links = re.findall(r'<a class="s-card__link[^"]*"\s+href=([^\s>]+)', html)
listing_ids = re.findall(r'data-listingid=(\d+)', html)

# Skip "Shop on eBay" placeholder entries
skip = 0
while skip < len(titles) and "Shop on eBay" in titles[skip]:
    skip += 1
titles = titles[skip:]
prices_raw = prices_raw[skip:]
links = links[skip:]

def parse_price(p):
    m = re.search(r'[\d,]+\.?\d*', p.replace(',', ''))
    return float(m.group()) if m else 0.0

items = []
prices_numeric = []
for i, t in enumerate(titles):
    price_str = prices_raw[i] if i < len(prices_raw) else "?"
    price_num = parse_price(price_str)
    date_str = dates[i] if i < len(dates) else ""
    link = links[i].strip('"').strip("'") if i < len(links) else ""
    # Clean up link
    if link and not link.startswith("http"):
        link = "https://ebay.com" + link
    link = link.split("?")[0] if link else ""

    prices_numeric.append(price_num)
    items.append({
        "title": t,
        "sold_price": price_str,
        "sold_price_num": price_num,
        "sold_date": date_str,
        "url": link
    })

parsed_file = f"{outfile_base}_parsed.json"
with open(parsed_file, "w") as f:
    json.dump(items, f, indent=2)

valid_prices = [p for p in prices_numeric if p > 0]
if valid_prices:
    avg = sum(valid_prices) / len(valid_prices)
    low = min(valid_prices)
    high = max(valid_prices)
    median = sorted(valid_prices)[len(valid_prices) // 2]

    print(f"\n  eBay Sold Price Summary ({len(valid_prices)} sales):")
    print(f"  {'─' * 40}")
    print(f"  Average:  ${avg:,.2f}")
    print(f"  Median:   ${median:,.2f}")
    print(f"  Low:      ${low:,.2f}")
    print(f"  High:     ${high:,.2f}")
    print(f"  {'─' * 40}")
    print(f"\n  Recent sales:")
    for i, item in enumerate(items[:12], 1):
        print(f"    {i:2d}. {item['sold_price']:>10s}  {item['sold_date']:>20s}  {item['title'][:50]}")
else:
    print(f"\n  No sold listings parsed. HTML: {len(html)} bytes")
    print(f"  Check raw: {outfile_base}.html")

print(f"\n  Full results: {parsed_file}")
PYEOF
