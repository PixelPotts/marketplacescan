#!/usr/bin/env bash
# Quick eBay sold price check - no Marketplace needed
# Usage: ./ebay_only.sh "item name" [condition]
# Great for quick price checks before buying something you found
#
# Examples:
#   ./ebay_only.sh "nintendo switch oled"
#   ./ebay_only.sh "dyson v15" used
#   ./ebay_only.sh "ps5 digital" new

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
bash "${SCRIPT_DIR}/ebay_sold.sh" "$@"
