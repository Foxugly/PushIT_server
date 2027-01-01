#!/usr/bin/env bash
#
# PushIT_server - server preparation, ONCE, as root (safe to re-run).
# The site has its own Unix user, without sudo (OPERATIONS.md §3.31):
#   /srv/pushit/PushIT_server  code and venv, pushit:pushit 750 - unreadable for the other sites
# nginx (www-data) only reads the other folders below.
set -euo pipefail
umask 027
ROOT=/srv/pushit
APP=$ROOT/PushIT_server
id pushit >/dev/null 2>&1 || useradd --system --user-group --home-dir "$ROOT/home" --no-create-home --shell /usr/sbin/nologin pushit
install -d -m 755 -o root -g root "$ROOT"
install -d -m 750 -o pushit -g pushit "$APP"
# pwsh (Exchange aliases) writes its caches in $HOME.
install -d -m 700 -o pushit -g pushit "$ROOT/home"
install -d -m 2750 -o pushit -g www-data "$ROOT/static"
install -d -m 2750 -o pushit -g www-data "$ROOT/media"
install -d -m 2750 -o pushit -g www-data "$ROOT/www"
[ -d "$APP/.git" ] || sudo -u pushit bash -c "umask 027; git clone --quiet https://github.com/Foxugly/PushIT_server.git $APP"
if [ ! -x "$APP/.venv/bin/python" ]; then
  sudo -u pushit bash -c "umask 027; cd $APP && /usr/bin/python3.14 -m venv .venv \
    && .venv/bin/pip install --quiet --no-cache-dir --require-hashes --no-deps -r requirements.txt && .venv/bin/pip check"
fi
echo "[box-setup] $(id pushit) ; $ROOT ready"
