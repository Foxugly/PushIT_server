#!/usr/bin/env bash
# =============================================================================
# PushIT — Deployment script
#
# Run as 'pushit' by GitHub Actions (OIDC -> SSM), or manually:
#   /srv/pushit/PushIT_server/deploy/deploy.sh
# =============================================================================
set -euo pipefail
umask 027   # nouveaux dirs 750 / fichiers 640 dès git/pip/collectstatic (OPERATIONS.md §3.1/§3.2)

APP_DIR="/srv/pushit/PushIT_server"
VENV="$APP_DIR/.venv"

cd "$APP_DIR"

echo ">>> Pulling latest code..."
# The CI passes the SHA that root checked is on main; a manual run follows main.
TARGET="${1:-origin/main}"
git fetch origin main
git cat-file -e "$TARGET^{commit}"
git reset --hard "$TARGET"

# The venv must run on $PYTHON (deadsnakes python3.14, root-owned in /usr/bin).
# A venv on another version is rebuilt at its final path — never built
# elsewhere and moved, since console-script shebangs (.venv/bin/gunicorn and
# .venv/bin/celery, used by the units) hard-code the venv path. The old one is
# kept as .venv.prev and put back if the rebuild fails.
PYTHON=/usr/bin/python3.14
PY_WANT="$("$PYTHON" -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
PY_HAVE="$("$VENV/bin/python" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null || echo none)"
if [ "$PY_HAVE" != "$PY_WANT" ]; then
    echo ">>> Rebuilding the venv: Python $PY_HAVE -> $PY_WANT..."
    rm -rf "$VENV.prev"
    if [ -e "$VENV" ]; then mv "$VENV" "$VENV.prev"; fi
    if ! { "$PYTHON" -m venv "$VENV"            && "$VENV/bin/pip" install --quiet --require-hashes --no-deps -r requirements.txt            && "$VENV/bin/pip" check; }; then
        echo "ERROR: venv rebuild failed; restoring the previous venv." >&2
        rm -rf "$VENV"
        if [ -e "$VENV.prev" ]; then mv "$VENV.prev" "$VENV"; fi
        exit 1
    fi
fi

echo ">>> Installing dependencies..."
# requirements.txt is a hash-pinned lock (uv pip compile from requirements.in),
# the exact set CI tested. A plain `pip install -r` of version ranges never
# upgraded what was already installed, so prod silently missed patch/security
# releases. --require-hashes refuses anything not in the lock, --no-deps refuses
# to resolve anything missing from it, and pip check fails on an incoherent set.
"$VENV/bin/pip" install --quiet --require-hashes --no-deps -r requirements.txt
"$VENV/bin/pip" check

# Load the SSM-fetched env so manage.py has SECRET_KEY, STATE, DB creds,
# etc. systemd injects this for the services via EnvironmentFile, but a manual
# command does not get it — we must source it here. (pushit-env-fetch.service
# writes this file at boot from SSM /pushit/prod/*.)
ENV_FILE="/run/pushit/.env"
if [ -f "$ENV_FILE" ]; then
    echo ">>> Loading env from $ENV_FILE..."
    # Parse literally (key=value), NOT `source`: this is a systemd
    # EnvironmentFile, and values (e.g. SECRET_KEY) may contain
    # shell-special chars ($ ` ( ) …) that `.` would expand/mangle — which
    # silently emptied SECRET_KEY and broke `migrate`. Mirrors systemd parsing.
    while IFS='=' read -r _k _v || [ -n "$_k" ]; do
        case "$_k" in ''|\#*) continue ;; esac
        export "$_k=$_v"
    done < "$ENV_FILE"
    unset _k _v
else
    echo "WARNING: $ENV_FILE missing — has pushit-env-fetch run? Trying without it." >&2
fi

echo ">>> Running migrations..."
"$VENV/bin/python" manage.py migrate --noinput

echo ">>> Collecting static files..."
"$VENV/bin/python" manage.py collectstatic --noinput

echo ">>> Normalizing permissions (idempotent: dirs 750 / files 640, no o-rwx, no g-w)..."
# deploy.sh runs as the user which OWNS the whole tree: no sudo needed.
chown -R pushit:pushit "$APP_DIR"
chmod -R g-w,o-rwx "$APP_DIR"

# No sudo: root restarts the services right after (.github/workflows/deploy.yml).
echo ">>> Code ready."
