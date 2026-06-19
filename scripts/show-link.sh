#!/bin/sh
# show-link.sh — print the t.me/proxy connection link for this teleproxy instance.
#
# Usage:
#   show-link.sh [/path/to/config.toml]
#
# The server IP is auto-detected (public IP via ifconfig.me).
# Override with:  SERVER=1.2.3.4 show-link.sh
# Override bin:   TELEPROXY=/usr/local/bin/teleproxy show-link.sh

set -eu

CONFIG="${1:-/etc/teleproxy/config.toml}"
TELEPROXY="${TELEPROXY:-teleproxy}"

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# ── port ─────────────────────────────────────────────────────────────────────
PORT=$(grep -E '^\s*port\s*=' "$CONFIG" | head -1 | sed 's/[^=]*=\s*//;s/[[:space:]]//g')
[ -n "$PORT" ] || die "could not find 'port' in $CONFIG"

# ── domain (used to build ee-prefixed secret) ─────────────────────────────────
# Handles all three config shapes:
#   domain = "example.com"
#   domain = "example.com:443"
#   domain = [{ name = "example.com", ... }]
DOMAIN=$(grep -E '^\s*domain\s*=' "$CONFIG" | head -1 | sed 's/[^=]*=\s*//;s/[[:space:]]//g;s/"//g' | cut -d: -f1)
# Table-array form: name = "example.com"
if [ -z "$DOMAIN" ] || printf '%s' "$DOMAIN" | grep -q '^\['; then
    DOMAIN=$(grep -E '^\s*name\s*=' "$CONFIG" | head -1 | sed 's/[^=]*=\s*//;s/[[:space:]]//g;s/"//g')
fi

# ── first secret key (32 hex chars = 16 bytes) ────────────────────────────────
KEY=$(grep -E '^\s*key\s*=' "$CONFIG" | head -1 | sed 's/[^=]*=\s*//;s/[[:space:]]//g;s/"//g')
[ -n "$KEY" ] || die "could not find a secret 'key' in $CONFIG"

# ── build the client secret ───────────────────────────────────────────────────
# Fake-TLS proxy: ee<key_hex><domain_hex>
# Plain proxy:    <key_hex>
if [ -n "$DOMAIN" ]; then
    # hex-encode the domain name byte by byte
    DOMAIN_HEX=$(printf '%s' "$DOMAIN" | od -A n -t x1 | tr -d ' \n')
    SECRET="ee${KEY}${DOMAIN_HEX}"
else
    SECRET="$KEY"
fi

# ── server IP ─────────────────────────────────────────────────────────────────
if [ -n "${SERVER:-}" ]; then
    IP="$SERVER"
else
    # Use explicit bind address if it's a real IP (not 0.0.0.0 / empty)
    BIND=$(grep -E '^\s*bind\s*=' "$CONFIG" | head -1 | sed 's/[^=]*=\s*//;s/[[:space:]]//g;s/"//g')
    if [ -n "$BIND" ] && [ "$BIND" != "0.0.0.0" ]; then
        IP="$BIND"
    else
        IP=$(curl -sf --max-time 5 https://ifconfig.me \
             || curl -sf --max-time 5 https://api.ipify.org \
             || die "could not detect public IP; set SERVER=x.x.x.x")
    fi
fi

# ── summary ──────────────────────────────────────────────────────────────────
printf 'Server : %s\n' "$IP"
printf 'Port   : %s\n' "$PORT"
if [ -n "$DOMAIN" ]; then
    printf 'TLS    : %s\n' "$DOMAIN"
else
    printf 'TLS    : (none — plain secret)\n'
fi
printf '\n'

# ── generate link ─────────────────────────────────────────────────────────────
exec "$TELEPROXY" link --server "$IP" --port "$PORT" --secret "$SECRET"
