#!/bin/sh
set -eu

export BACKEND_URL="${BACKEND_URL:-http://backend:5000}"
ASSETS_BASE_URL="${ASSETS_BASE_URL:-/assets}"
ASSETS_BASE_URL="${ASSETS_BASE_URL%/}"

envsubst '${BACKEND_URL}' < /etc/nginx/nginx.conf.template > /etc/nginx/conf.d/default.conf

cat <<EOF > /usr/share/nginx/html/config.js
window.APP_CONFIG = { ASSETS_BASE_URL: "${ASSETS_BASE_URL}" };
EOF

exec nginx -g 'daemon off;'
