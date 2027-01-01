# Gunicorn config for PushIT API (prod).
# Bound to a local TCP port; nginx reverse-proxies to it (127.0.0.1:8001).
# Matches the convention of the other Django services on this server.

bind = "127.0.0.1:8001"
workers = 3
worker_class = "sync"
timeout = 60
graceful_timeout = 30
keepalive = 5

# Requests: nginx (/var/log/nginx/pushit-api_access.log). Errors: journalctl -u pushit-gunicorn.
accesslog = None
errorlog = "-"
loglevel = "info"

preload_app = True

# gunicorn >= 25.1 opens a control socket (gunicornc) by default, in
# $XDG_RUNTIME_DIR or ~/.gunicorn/gunicorn.ctl. Not used here.
control_socket_disable = True
