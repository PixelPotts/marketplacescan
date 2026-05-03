#!/usr/bin/env bash
# Check eBay sold/completed listings for an item
# Usage: ./ebay_sold.sh "search query" [condition]
# condition: "used" or "new" (optional, default: all)
#
# No auth needed - scrapes public eBay search results

set -euo pipefail

QUERY="${1:?Usage: $0 \"search query\" [condition]}"
CONDITION="${2:-}"
RESULTS_DIR="/mnt/1tb-ssd/random/marketplacescan/results"

mkdir -p "$RESULTS_DIR"

# Build eBay search URL with sold filter
ENCODED_QUERY=$(python3 -c "import urllib.parse; print(urllib.parse.quote('$QUERY'))")

# LH_Sold=1 & LH_Complete=1 = show only sold/completed items
URL="https://www.ebay.com/sch/i.html?_nkw=${ENCODED_QUERY}&LH_Sold=1&LH_Complete=1&_sop=13&rt=nc"

# Add condition filter
case "${CONDITION,,}" in
    new)  URL="${URL}&LH_ItemCondition=1000" ;;
    used) URL="${URL}&LH_ItemCondition=3000" ;;
esac

SAFE_QUERY=$(echo "$QUERY" | tr ' ' '_' | tr -cd '[:alnum:]_-')
OUTFILE="${RESULTS_DIR}/ebay_${SAFE_QUERY}_$(date +%s).html"

echo "[*] Checking eBay sold prices for: $QUERY"
echo "[*] Condition: ${CONDITION:-any}"

curl -s "$URL" \
    -H 'accept: text/html,application/xhtml+xml' \
    -H 'accept-language: en-US,en;q=0.9' \
    -H 'user-agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36' \
    -o "$OUTFILE" 2>/dev/null

if [[ ! -s "$OUTFILE" ]]; then
    echo "ERROR: Empty response from eBay"
    exit 1
fi

# Parse sold listings from HTML
python3 - "$OUTFILE" <<'PYEOF'
import re, sys, json
from html.parser import HTMLParser

html_file = sys.argv[1]
with open(html_file, "r", errors="replace") as f:
    html = f.read()

items = []

# Extract listing data using regex patterns on the HTML
# eBay sold listings have specific patterns we can match

# Find all sold item blocks - srp-results items
# Pattern: item title, sold price, sold date
title_pattern = re.compile(
    r'<div class="s-item__title"[^>]*><span[^>]*>([^<]+)</span>',
    re.DOTALL
)
price_pattern = re.compile(
    r'<span class="s-item__price"><span class="POSITIVE"[^>]*>([^<]+)</span>',
    re.DOTALL
)
# Alternate price pattern
price_pattern2 = re.compile(
    r'<span class="s-item__price">\s*<span[^>]*>([^<]+)</span>',
    re.DOTALL
)
date_pattern = re.compile(
    r'<span class="s-item__ended-date[^"]*"[^>]*>([^<]+)</span>',
    re.DOTALL
)
# Also try POSITIVE class for date
date_pattern2 = re.compile(
    r'<span class="POSITIVE BOLD"[^>]*>([^<]+)</span>',
    re.DOTALL
)

link_pattern = re.compile(
    r'<a[^>]*class="s-item__link"[^>]*href="([^"]+)"',
    re.DOTALL
)

titles = [m.group(1).strip() for m in title_pattern.finditer(html)]
prices_raw = [m.group(1).strip() for m in price_pattern.finditer(html)]
if not prices_raw:
    prices_raw = [m.group(1).strip() for m in price_pattern2.finditer(html)]
dates = [m.group(1).strip() for m in date_pattern.finditer(html)]
if not dates:
    dates = [m.group(1).strip() for m in date_pattern2.finditer(html)]
links = [m.group(1).strip() for m in link_pattern.finditer(html)]

# Skip the first result if it's "Shop on eBay" placeholder
skip = 0
if titles and "Shop on eBay" in titles[0]:
    skip = 1

titles = titles[skip:]
prices_raw = prices_raw[skip:]
links = links[skip:]

# Parse numeric prices
def parse_price(p):
    m = re.search(r'[\d,]+\.?\d*', p.replace(',', ''))
    return float(m.group()) if m else 0.0

prices_numeric = []
for i, t in enumerate(titles):
    price_str = prices_raw[i] if i < len(prices_raw) else "?"
    price_num = parse_price(price_str)
    date_str = dates[i] if i < len(dates) else ""
    link = links[i] if i < len(links) else ""

    prices_numeric.append(price_num)
    items.append({
        "title": t,
        "sold_price": price_str,
        "sold_price_num": price_num,
        "sold_date": date_str,
        "url": link.split("?")[0] if link else ""
    })

# Save parsed
parsed_file = html_file.replace(".html", "_parsed.json")
with open(parsed_file, "w") as f:
    json.dump(items, f, indent=2)

# Stats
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
    for i, item in enumerate(items[:10], 1):
        print(f"    {i:2d}. {item['sold_price']:>10s}  {item['title'][:55]}")
else:
    print("\n  No sold listings found. Try a broader search term.")

print(f"\n  Full results: {parsed_file}")
PYEOF
