#!/bin/bash
# Compila, instala en /Applications y abre QuotaBar.
set -euo pipefail
cd "$(dirname "$0")"
scripts/package.sh "$@"
pkill -x QuotaBar 2>/dev/null || true
rm -rf /Applications/QuotaBar.app
cp -R build/QuotaBar.app /Applications/QuotaBar.app
echo "Instalada en /Applications/QuotaBar.app"
open /Applications/QuotaBar.app
