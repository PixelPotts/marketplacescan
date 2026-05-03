#!/usr/bin/env bash
# Flip Scanner - Search Marketplace, cross-reference eBay sold prices
# Usage: ./flip_scan.sh "search query" [max_marketplace_price] [radius_km]
#
# Combines fbmp_search.sh + ebay_sold.sh and shows profit opportunities

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
QUERY="${1:?Usage: $0 \"search query\" [max_marketplace_price] [radius_km]}"
MAX_PRICE="${2:-}"
RADIUS="${3:-40}"
RESULTS_DIR="${SCRIPT_DIR}/results"

mkdir -p "$RESULTS_DIR"

echo "╔══════════════════════════════════════════════════════════╗"
echo "║              FLIP SCANNER - Find Profit                 ║"
echo "╚══════════════════════════════════════════════════════════╝"
echo ""
echo "  Query: $QUERY"
echo "  Max marketplace price: ${MAX_PRICE:-any}"
echo "  Radius: ${RADIUS}km"
echo ""

# Step 1: Search Facebook Marketplace
echo "━━━ Step 1: Searching Facebook Marketplace ━━━"
bash "${SCRIPT_DIR}/fbmp_search.sh" "$QUERY" "${MAX_PRICE}" "${RADIUS}" 2>&1

echo ""
echo "━━━ Step 2: Checking eBay Sold Prices ━━━"
bash "${SCRIPT_DIR}/ebay_sold.sh" "$QUERY" 2>&1

echo ""
echo "━━━ Step 3: Profit Analysis ━━━"

# Find the most recent parsed files
FBMP_FILE=$(ls -t "${RESULTS_DIR}"/fbmp_*_parsed.json 2>/dev/null | head -1)
EBAY_FILE=$(ls -t "${RESULTS_DIR}"/ebay_*_parsed.json 2>/dev/null | head -1)

if [[ -z "$FBMP_FILE" || -z "$EBAY_FILE" ]]; then
    echo "  Missing data for comparison. Check individual search results."
    exit 1
fi

python3 - "$FBMP_FILE" "$EBAY_FILE" <<'PYEOF'
import json, sys, re

fbmp_file = sys.argv[1]
ebay_file = sys.argv[2]

with open(fbmp_file) as f:
    mp_items = json.load(f)
with open(ebay_file) as f:
    ebay_items = json.load(f)

# Get eBay median sold price
ebay_prices = [i["sold_price_num"] for i in ebay_items if i.get("sold_price_num", 0) > 0]
if not ebay_prices:
    print("  No eBay sold data to compare against.")
    sys.exit(0)

ebay_avg = sum(ebay_prices) / len(ebay_prices)
ebay_median = sorted(ebay_prices)[len(ebay_prices) // 2]

def parse_price(p):
    m = re.search(r'[\d,]+\.?\d*', str(p).replace(',', ''))
    return float(m.group()) if m else 0.0

# eBay fees ~13% + shipping estimate
EBAY_FEE_PCT = 0.13
SHIPPING_EST = 12.00

print(f"\n  eBay baseline: avg ${ebay_avg:,.2f} / median ${ebay_median:,.2f}")
print(f"  Fee estimate: {EBAY_FEE_PCT*100:.0f}% + ~${SHIPPING_EST:.0f} shipping")
print(f"\n  {'─' * 58}")
print(f"  {'#':>3s}  {'MP Price':>9s}  {'eBay Med':>9s}  {'Net Profit':>10s}  {'ROI':>6s}  Title")
print(f"  {'─' * 58}")

opportunities = []
for item in mp_items:
    mp_price = parse_price(item.get("price", "0"))
    if mp_price <= 0:
        continue

    # Net after eBay fees
    ebay_net = ebay_median * (1 - EBAY_FEE_PCT) - SHIPPING_EST
    profit = ebay_net - mp_price
    roi = (profit / mp_price * 100) if mp_price > 0 else 0

    opportunities.append({
        **item,
        "mp_price_num": mp_price,
        "ebay_net": ebay_net,
        "profit": profit,
        "roi": roi
    })

# Sort by profit descending
opportunities.sort(key=lambda x: x["profit"], reverse=True)

for i, opp in enumerate(opportunities[:15], 1):
    marker = "✓" if opp["profit"] > 0 else "✗"
    print(f"  {marker} {i:2d}  ${opp['mp_price_num']:>8.2f}  ${ebay_median:>8.2f}  ${opp['profit']:>9.2f}  {opp['roi']:>5.0f}%  {opp['title'][:35]}")

profitable = [o for o in opportunities if o["profit"] > 20]
print(f"\n  {'═' * 58}")
print(f"  {len(profitable)} items with >$20 profit potential out of {len(opportunities)} listings")

if profitable:
    print(f"\n  TOP PICKS:")
    for i, p in enumerate(profitable[:5], 1):
        print(f"    {i}. BUY ${p['mp_price_num']:.0f} → SELL ~${p['ebay_net']:.0f} = ${p['profit']:.0f} profit ({p['roi']:.0f}% ROI)")
        print(f"       {p['title'][:50]}")
        print(f"       {p.get('url', '')}")
PYEOF
