#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
export HOST="${HOST:-0.0.0.0}"

case "${1:-}" in
  account)
    NAME="${2:?usage: run.sh account NAME [--remove]}"
    if [ "${3:-}" = "--remove" ]; then
      COOP_ACCOUNT="$NAME" COOP_ACCOUNT_REMOVE=yes bin/coop
      echo "Removed the account $NAME."
    else
      read -rsp "New password for $NAME: " FIRST; echo
      read -rsp "Type it again: " SECOND; echo
      [ "$FIRST" = "$SECOND" ] || { echo "The passwords do not match." >&2; exit 1; }
      [ "${#FIRST}" -ge 8 ] && [ "${#FIRST}" -le 200 ] || { echo "A password is 8 to 200 characters." >&2; exit 1; }
      COOP_ACCOUNT="$NAME" COOP_ACCOUNT_PASSWORD="$FIRST" bin/coop
      echo "Saved the password for $NAME. Anyone logged on as $NAME has to log on again."
    fi
    exit
    ;;
esac

CONFIG="${COOP_ROOT:+$COOP_ROOT/config}"
KEY="${COOP_SESSION_KEY_FILE:-${CONFIG:-$HOME/.config/coop}/session.key}"
if [ ! -s "$KEY" ]; then
  mkdir -p "$(dirname "$KEY")"
  head -c 48 /dev/urandom | base64 -w0 > "$KEY"
fi
exec bin/coop "$@"
