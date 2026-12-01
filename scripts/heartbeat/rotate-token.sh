#!/bin/bash
# Rotates the GitHub token the Apps Script heartbeat uses to start the ingest workflows.
#
#   scripts/heartbeat/rotate-token.sh          # regenerate, check, start a run, hand it to Apps Script
#   scripts/heartbeat/rotate-token.sh --code   # also copy Code.gs, to paste it into the project
#
# GitHub has no API to create or regenerate fine-grained tokens, so that step is done by hand in the
# page this opens: choose the longest expiration offered (a custom date a year ahead), keep the
# repository and Actions: read and write, and regenerate. The token is read without echo, checked
# against GitHub, used to start ingest-hourly, then put on the clipboard for the script property
# GITHUB_TOKEN and wiped from it afterwards. It is never written to disk.
set -euo pipefail

REPO="lucferbux/embalse-san-juan"
TOKEN_ID="${TOKEN_ID:-22128834}" # "Embalse San Juan programador"
HERE="$(cd "$(dirname "$0")" && pwd)"
API="https://api.github.com/repos/$REPO"

open "https://github.com/settings/personal-access-tokens/$TOKEN_ID/regenerate"
echo "1. In GitHub: expiration as far ahead as allowed, then 'Regenerate token' and copy it."
printf "2. Paste the token here (hidden) and press Enter: "
read -rs TOKEN
echo
[ -n "$TOKEN" ] || { echo "No token given." >&2; exit 1; }

headers="$(mktemp)"
trap 'rm -f "$headers"' EXIT
code="$(curl -s -o /dev/null -D "$headers" -w '%{http_code}' \
    -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" "$API/actions/workflows")"
[ "$code" = 200 ] || { echo "GitHub answered $code reading the workflows: wrong token or repository." >&2; exit 1; }
expires="$(grep -i '^github-authentication-token-expiration:' "$headers" | cut -d' ' -f2- | tr -d '\r' || true)"
echo "ok    token can read $REPO (expires: ${expires:-never})"

code="$(curl -s -o /dev/null -w '%{http_code}' -X POST \
    -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
    -d '{"ref":"main"}' "$API/actions/workflows/ingest-hourly.yml/dispatches")"
[ "$code" = 204 ] || { echo "GitHub answered $code starting ingest-hourly: the token needs Actions: read and write." >&2; exit 1; }
echo "ok    ingest-hourly started with the new token"

printf '%s' "$TOKEN" | pbcopy
unset TOKEN
open "https://script.google.com/home"
echo "3. The token is on the clipboard. In the heartbeat project: Project Settings > Script Properties >"
echo "   edit GITHUB_TOKEN, paste, Save script properties."
read -rp "   Press Enter when it's saved (the clipboard is cleared then). " _
pbcopy </dev/null
echo "ok    clipboard cleared"

if [ "${1:-}" = "--code" ]; then
    pbcopy <"$HERE/Code.gs"
    echo "4. Code.gs is on the clipboard: replace the project's Code.gs with it and save."
fi
echo "Check the next hourly run at https://github.com/$REPO/actions"
