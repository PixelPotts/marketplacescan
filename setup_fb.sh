#!/usr/bin/env bash
# Facebook Marketplace - Cookie & Token Setup
# Run this interactively and it walks you through everything.

set -euo pipefail

CONFIG_DIR="$HOME/.config/marketplacescan"
TMPFILE=$(mktemp /tmp/fbmp_curl_XXXXX.txt)
trap "rm -f $TMPFILE" EXIT
mkdir -p "$CONFIG_DIR"

cat <<'BANNER'
╔══════════════════════════════════════════════════════════════════╗
║         Facebook Marketplace - One-Time Setup                   ║
║                                                                  ║
║  We need to capture your browser session so curl can talk to     ║
║  Facebook's GraphQL API. This takes ~2 minutes.                  ║
╚══════════════════════════════════════════════════════════════════╝

BANNER

echo "═══ STEP 1: Open Facebook Marketplace in Chrome ═══"
echo ""
echo "  1. Open Chrome (or Chromium/Brave/Edge — any Chromium-based browser)"
echo "  2. Go to: https://www.facebook.com/marketplace"
echo "  3. Make sure you are LOGGED IN"
echo ""
read -p "  Press Enter when you're on the Marketplace page... "

echo ""
echo "═══ STEP 2: Open DevTools Network Tab ═══"
echo ""
echo "  1. Press F12 (or Ctrl+Shift+I) to open DevTools"
echo "  2. Click the 'Network' tab at the top of DevTools"
echo "  3. In the filter bar, type:  graphql"
echo "     (this filters to only show GraphQL requests)"
echo ""
echo "     ┌─────────────────────────────────────────────────┐"
echo "     │ Elements  Console  Sources  [Network]  ...      │"
echo "     │                                                  │"
echo "     │ Filter: [graphql_________________]  ☑ Fetch/XHR │"
echo "     │                                                  │"
echo "     │  Name          Status  Type    Size              │"
echo "     │  (waiting for requests...)                       │"
echo "     └─────────────────────────────────────────────────┘"
echo ""
read -p "  Press Enter when DevTools Network tab is open with 'graphql' filter... "

echo ""
echo "═══ STEP 3: Trigger a Marketplace Search ═══"
echo ""
echo "  1. In the Marketplace search bar, type something simple like: chair"
echo "  2. Press Enter to search"
echo "  3. WAIT for results to load (you should see listing cards appear)"
echo "  4. You should see several 'graphql' requests in the Network tab"
echo ""
read -p "  Press Enter when results have loaded... "

echo ""
echo "═══ STEP 4: Find the RIGHT GraphQL request ═══"
echo ""
echo "  IMPORTANT: There will be MULTIPLE graphql requests. You need the"
echo "  SEARCH RESULTS one, NOT the search-history mutation."
echo ""
echo "  Click each graphql request and check the 'Payload' tab."
echo "  Look at the 'fb_api_req_friendly_name' field:"
echo ""
echo "     ┌─────────────────────────────────────────────────────┐"
echo "     │ Headers  Preview  Response  [Payload]                │"
echo "     │                                                      │"
echo "     │  Form Data:                                          │"
echo "     │    fb_api_req_friendly_name:                         │"
echo "     │                                                      │"
echo "     │  ✗ WRONG (skip these):                               │"
echo "     │    ...HistoryAddInterestedSearchMutation              │"
echo "     │    ...LogMarketplace...                               │"
echo "     │    ...Mutation (anything ending in Mutation)          │"
echo "     │                                                      │"
echo "     │  ✓ CORRECT (use this one):                           │"
echo "     │    ...MarketplaceSearch...Query                       │"
echo "     │    ...SearchContent...Query                           │"
echo "     │    ...CategoryFeed...Query                            │"
echo "     │    (anything ending in 'Query' with 'Search' in it)  │"
echo "     │                                                      │"
echo "     │  Also confirm the variables field contains:           │"
echo "     │    \"buyLocation\" or \"latitude\"                       │"
echo "     │    \"count\": 24 (or similar number)                   │"
echo "     └─────────────────────────────────────────────────────┘"
echo ""
echo "  TIP: The correct request is usually the LARGEST one by Size."
echo "       You can click the 'Size' column header to sort."
echo ""
echo "  TIP: If you click 'Preview' tab, the correct request will"
echo "       have a big nested structure with listing titles/prices."
echo "       The wrong ones will just have {\"data\":{\"...\":null}}"
echo ""
read -p "  Press Enter when you've found the search results request... "

echo ""
echo "═══ STEP 5: Copy as cURL ═══"
echo ""
echo "  1. RIGHT-CLICK on that graphql request in the Name column"
echo "  2. Go to: Copy → Copy as cURL (bash)"
echo ""
echo "     ┌─────────────────────────────────────────────────┐"
echo "     │  (right-click on 'graphql')                      │"
echo "     │  ┌──────────────────────────┐                    │"
echo "     │  │ Copy                   ► │                    │"
echo "     │  │  ┌─────────────────────┐ │                    │"
echo "     │  │  │ Copy as cURL (bash) │◄├── CLICK THIS       │"
echo "     │  │  │ Copy as fetch       │ │                    │"
echo "     │  │  │ Copy request headers│ │                    │"
echo "     │  │  └─────────────────────┘ │                    │"
echo "     │  └──────────────────────────┘                    │"
echo "     └─────────────────────────────────────────────────┘"
echo ""

echo "═══ STEP 6: Paste it here ═══"
echo ""
echo "  Paste the entire curl command below."
echo "  It will be VERY long (multiple lines). That's normal."
echo "  When done pasting, press Enter, then type END on a new line and press Enter."
echo ""
echo "  (Paste now, then type END on its own line when done):"
echo ""

# Save curl to a temp file (avoids bash variable expansion issues)
while IFS= read -r line; do
    [[ "$line" == "END" ]] && break
    printf '%s ' "$line" >> "$TMPFILE"
done

if [[ ! -s "$TMPFILE" ]]; then
    echo "ERROR: No curl command received."
    exit 1
fi

echo ""
echo "[*] Parsing your curl command..."

# Parse with Python reading from the temp file (not via bash variable)
python3 /dev/stdin "$CONFIG_DIR" "$TMPFILE" <<'PYEOF'
import re, sys, json
from urllib.parse import unquote

config_dir = sys.argv[1]
tmpfile = sys.argv[2]

with open(tmpfile, "r") as f:
    curl_cmd = f.read()

config = {}

# ── Extract cookie header ──
# Chrome "Copy as cURL" uses single quotes: -H 'cookie: ...'
cookie_match = re.search(r"""-H\s+'[Cc]ookie:\s*([^']+)'""", curl_cmd)
if not cookie_match:
    cookie_match = re.search(r"""-H\s+"[Cc]ookie:\s*([^"]+)" """, curl_cmd)
if cookie_match:
    config["cookies"] = cookie_match.group(1).strip()
    print(f"  ✓ Cookies extracted ({len(config['cookies'])} chars)")
else:
    print("  ✗ WARNING: Could not find cookies")

# ── Extract all headers ──
headers = {}
for m in re.finditer(r"""-H\s+'([^:]+):\s*((?:[^'\\]|\\.)*)'""", curl_cmd):
    headers[m.group(1).strip().lower()] = m.group(2).strip()
for m in re.finditer(r"""-H\s+"([^:]+):\s*((?:[^"\\]|\\.)*)" """, curl_cmd):
    headers[m.group(1).strip().lower()] = m.group(2).strip()
config["headers"] = headers
print(f"  ✓ {len(headers)} headers extracted")

# ── Extract POST body ──
# The --data-raw or --data or -d section contains all tokens
# Chrome formats: --data-raw 'key=val&key=val...'
body = ""
body_match = re.search(r"""--data(?:-raw)?\s+'((?:[^'\\]|\\.)*)'""", curl_cmd)
if not body_match:
    body_match = re.search(r"""--data(?:-raw)?\s+"((?:[^"\\]|\\.)*)" """, curl_cmd)
if not body_match:
    # Sometimes it's --data-urlencode or just inline
    body_match = re.search(r"""--data(?:-raw)?\s+(\S+)""", curl_cmd)
if body_match:
    body = unquote(body_match.group(1))
    print(f"  ✓ POST body found ({len(body)} chars)")
else:
    # Fall back to searching the whole curl command for known tokens
    body = curl_cmd
    print("  ⚠ Could not isolate POST body, searching full command")

# ── Extract individual tokens from body ──
def extract(pattern, source, label):
    m = re.search(pattern, source)
    if m:
        val = unquote(m.group(1))
        config[label] = val
        return val
    return None

fb_dtsg = extract(r'fb_dtsg=([^&\s\'\"]+)', body, "fb_dtsg")
if fb_dtsg:
    print(f"  ✓ fb_dtsg: {fb_dtsg[:20]}...")
else:
    print("  ✗ WARNING: No fb_dtsg token")

doc_id = extract(r'doc_id=(\d+)', body, "doc_id")
if doc_id:
    print(f"  ✓ doc_id: {doc_id}")
else:
    print("  ✗ WARNING: No doc_id")

friendly_name = None
fn_match = re.search(r'fb_api_req_friendly_name=([^&\s\'\"]+)', body)
if fn_match:
    friendly_name = unquote(fn_match.group(1))
    print(f"  ✓ Query name: {friendly_name}")
    if "Mutation" in friendly_name:
        print("")
        print("  ╔═══════════════════════════════════════════════════════╗")
        print("  ║  ⚠  WARNING: This looks like a MUTATION, not a      ║")
        print("  ║     search QUERY. You may have copied the wrong      ║")
        print("  ║     graphql request. Look for one ending in 'Query'  ║")
        print("  ║     with 'Search' or 'Marketplace' in the name.     ║")
        print("  ╚═══════════════════════════════════════════════════════╝")
        print("")

user_id = extract(r'__user=(\d+)', body, "user_id")
if user_id:
    print(f"  ✓ user_id: {user_id}")

extract(r'lsd=([^&\s\'\"]+)', body, "lsd")
extract(r'jazoest=(\d+)', body, "jazoest")
extract(r'__a=(\d+)', body, "__a")
extract(r'__req=([^&\s\'\"]+)', body, "__req")
extract(r'__hs=([^&\s\'\"]+)', body, "__hs")
extract(r'__rev=(\d+)', body, "__rev")
extract(r'__comet_req=(\d+)', body, "__comet_req")
extract(r'__spin_r=([^&\s\'\"]+)', body, "__spin_r")
extract(r'__spin_b=([^&\s\'\"]+)', body, "__spin_b")
extract(r'__spin_t=([^&\s\'\"]+)', body, "__spin_t")

# ── Extract location from variables ──
vars_match = re.search(r'variables=([^&\s\'\"]+)', body)
if vars_match:
    try:
        vars_json = json.loads(unquote(vars_match.group(1)))
        loc = vars_json.get("buyLocation", {})
        if loc:
            config["latitude"] = loc.get("latitude")
            config["longitude"] = loc.get("longitude")
            print(f"  ✓ Location: lat={config['latitude']}, lng={config['longitude']}")
    except Exception:
        pass

# ── Save ──
config["_friendly_name"] = friendly_name or "unknown"
config_file = f"{config_dir}/fb_config.json"
with open(config_file, "w") as f:
    json.dump(config, f, indent=2)

if "cookies" in config:
    with open(f"{config_dir}/fb_cookies.txt", "w") as f:
        f.write(config["cookies"])

# ── Validation ──
issues = []
if "cookies" not in config:
    issues.append("No cookies")
if "fb_dtsg" not in config:
    issues.append("No fb_dtsg")
if "doc_id" not in config:
    issues.append("No doc_id")
if friendly_name and "Mutation" in friendly_name:
    issues.append("Wrong request type (Mutation instead of Query)")

if issues:
    print(f"\n  ⚠ Issues: {', '.join(issues)}")
    if "Mutation" in str(issues):
        print("  → Re-run setup and copy the correct request (see Step 4)")
else:
    print(f"\n  ✓ All critical tokens found!")

print(f"\n  Config saved to: {config_file}")
PYEOF

echo ""
echo "═══ STEP 7: Test the connection ═══"
echo ""
read -p "  Want to run a test search now? (y/n) " TEST_NOW

if [[ "${TEST_NOW,,}" == "y" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
    echo ""
    bash "${SCRIPT_DIR}/fbmp_search.sh" "chair" "" "40" 2>&1 || true
fi

echo ""
echo "═══ SETUP COMPLETE ═══"
echo ""
echo "  Config location: $CONFIG_DIR/fb_config.json"
echo ""
echo "  Usage:"
echo "    ./fbmp_search.sh \"nintendo switch\" 200 40"
echo "    ./flip_scan.sh \"dyson v15\" 150 40"
echo ""
echo "  NOTE: Facebook cookies expire every few weeks."
echo "        If searches stop working, re-run this setup."
echo ""
