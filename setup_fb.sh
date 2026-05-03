#!/usr/bin/env bash
# Facebook Marketplace - Cookie & Token Setup
# Run this interactively and it walks you through everything.

set -euo pipefail

CONFIG_DIR="$HOME/.config/marketplacescan"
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
echo "  3. You should see several 'graphql' requests appear in the Network tab"
echo ""
echo "     ┌─────────────────────────────────────────────────┐"
echo "     │ Filter: [graphql_________________]               │"
echo "     │                                                  │"
echo "     │  Name               Status  Type                 │"
echo "     │  graphql            200     fetch    ◄── this    │"
echo "     │  graphql            200     fetch                │"
echo "     │  graphql            200     fetch                │"
echo "     └─────────────────────────────────────────────────┘"
echo ""
echo "  4. Click on each 'graphql' request and look at the 'Payload' tab"
echo "  5. Look for one where the payload contains:"
echo "       doc_id: (some number)"
echo "       variables: (JSON with 'marketplace' or 'buyLocation' in it)"
echo ""
echo "     ┌─────────────────────────────────────────────────┐"
echo "     │ Headers  Preview  Response  [Payload]            │"
echo "     │                                                  │"
echo "     │  Form Data:                                      │"
echo "     │    fb_dtsg: AQHR...long_token...                 │"
echo "     │    doc_id: 7997834063559953        ◄── NEED THIS │"
echo "     │    variables: {\"buyLocation\":...  ◄── GOOD SIGN │"
echo "     └─────────────────────────────────────────────────┘"
echo ""
echo "  TIP: If you see multiple graphql requests, the marketplace"
echo "       search one usually has 'buyLocation' in the variables."
echo ""
read -p "  Press Enter when you've found the right graphql request... "

echo ""
echo "═══ STEP 4: Copy as cURL ═══"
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
echo "  3. The curl command is now in your clipboard."
echo ""

echo "═══ STEP 5: Paste it here ═══"
echo ""
echo "  Paste the entire curl command below."
echo "  It will be VERY long (multiple lines). That's normal."
echo "  When done pasting, press Enter, then type END on a new line and press Enter."
echo ""
echo "  (Paste now, then type END on its own line when done):"
echo ""

CURL_CMD=""
while IFS= read -r line; do
    [[ "$line" == "END" ]] && break
    CURL_CMD="${CURL_CMD}${line} "
done

if [[ -z "$CURL_CMD" ]]; then
    echo "ERROR: No curl command received."
    exit 1
fi

echo ""
echo "[*] Parsing your curl command..."

# Extract all the pieces we need
python3 - "$CONFIG_DIR" <<PYEOF
import re, sys, json

config_dir = sys.argv[1]
curl_cmd = """${CURL_CMD}"""

config = {}

# Extract cookie header
cookie_match = re.search(r"-H\s+'cookie:\s*([^']+)'", curl_cmd, re.IGNORECASE)
if not cookie_match:
    cookie_match = re.search(r'-H\s+"cookie:\s*([^"]+)"', curl_cmd, re.IGNORECASE)
if cookie_match:
    config["cookies"] = cookie_match.group(1)
    print("  ✓ Cookies extracted")
else:
    print("  ✗ WARNING: Could not find cookies in curl command")

# Extract all headers (we'll save them all)
headers = {}
for m in re.finditer(r"-H\s+'([^:]+):\s*([^']*)'", curl_cmd):
    headers[m.group(1).lower()] = m.group(2)
for m in re.finditer(r'-H\s+"([^:]+):\s*([^"]*)"', curl_cmd):
    headers[m.group(1).lower()] = m.group(2)
config["headers"] = headers
print(f"  ✓ {len(headers)} headers extracted")

# Extract POST data - look for fb_dtsg
dtsg_match = re.search(r'fb_dtsg=([^&\s]+)', curl_cmd)
if dtsg_match:
    config["fb_dtsg"] = dtsg_match.group(1)
    print("  ✓ fb_dtsg token extracted")
else:
    print("  ✗ WARNING: Could not find fb_dtsg token")

# Extract doc_id
docid_match = re.search(r'doc_id=(\d+)', curl_cmd)
if docid_match:
    config["doc_id"] = docid_match.group(1)
    print(f"  ✓ doc_id extracted: {docid_match.group(1)}")
else:
    print("  ✗ WARNING: Could not find doc_id")

# Extract __user
user_match = re.search(r'__user=(\d+)', curl_cmd)
if user_match:
    config["user_id"] = user_match.group(1)
    print(f"  ✓ user_id extracted: {user_match.group(1)}")

# Extract __a
a_match = re.search(r'__a=(\d+)', curl_cmd)
if a_match:
    config["__a"] = a_match.group(1)

# Extract __req
req_match = re.search(r'__req=(\w+)', curl_cmd)
if req_match:
    config["__req"] = req_match.group(1)

# Extract __hs
hs_match = re.search(r'__hs=([^&\s]+)', curl_cmd)
if hs_match:
    config["__hs"] = hs_match.group(1)

# Extract __rev
rev_match = re.search(r'__rev=(\d+)', curl_cmd)
if rev_match:
    config["__rev"] = rev_match.group(1)

# Extract __comet_req
comet_match = re.search(r'__comet_req=(\d+)', curl_cmd)
if comet_match:
    config["__comet_req"] = comet_match.group(1)

# Extract lsd
lsd_match = re.search(r'lsd=([^&\s]+)', curl_cmd)
if lsd_match:
    config["lsd"] = lsd_match.group(1)
    print("  ✓ lsd token extracted")

# Extract jazoest
jaz_match = re.search(r'jazoest=(\d+)', curl_cmd)
if jaz_match:
    config["jazoest"] = jaz_match.group(1)

# Extract __spin_r, __spin_b, __spin_t
for spin in ['__spin_r', '__spin_b', '__spin_t']:
    sm = re.search(rf'{spin}=([^&\s]+)', curl_cmd)
    if sm:
        config[spin] = sm.group(1)

# Also save the raw curl command for reference
config["_raw_curl_truncated"] = curl_cmd[:500] + "..."

# Extract variables to get user's location
vars_match = re.search(r'variables=([^&]+)', curl_cmd)
if vars_match:
    from urllib.parse import unquote
    try:
        vars_json = json.loads(unquote(vars_match.group(1)))
        loc = vars_json.get("buyLocation", {})
        if loc:
            config["latitude"] = loc.get("latitude")
            config["longitude"] = loc.get("longitude")
            print(f"  ✓ Location: lat={config['latitude']}, lng={config['longitude']}")
    except Exception:
        pass

# Save config
config_file = f"{config_dir}/fb_config.json"
with open(config_file, "w") as f:
    json.dump(config, f, indent=2)

# Also save raw cookies separately for backward compat
if "cookies" in config:
    with open(f"{config_dir}/fb_cookies.txt", "w") as f:
        f.write(config["cookies"])

# Validation
issues = []
if "cookies" not in config:
    issues.append("No cookies found")
if "fb_dtsg" not in config:
    issues.append("No fb_dtsg token found")
if "doc_id" not in config:
    issues.append("No doc_id found")

if issues:
    print(f"\n  ⚠ Issues: {', '.join(issues)}")
    print("  The script may still work, but some requests might fail.")
else:
    print(f"\n  ✓ All critical tokens found!")

print(f"\n  Config saved to: {config_file}")
PYEOF

echo ""
echo "═══ STEP 6: Test the connection ═══"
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
