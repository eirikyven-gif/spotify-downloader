#!/usr/bin/env bash
set -euo pipefail

bin="$1"
work="$2"
mkdir -p "$work/home"
cd "$work"
export HOME="$work/home" PATH="$bin:$PATH" BROWSER=/usr/bin/true
"$bin/spotdl" web --host 127.0.0.1 --port 18800 --keep-alive --audio youtube --ffmpeg "$bin/ffmpeg" >server.log 2>&1 &
server=$!
trap 'kill -TERM "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true' EXIT
url=http://127.0.0.1:18800
for ((attempt = 0; attempt < 60; attempt++)); do
    if ! kill -0 "$server" 2>/dev/null; then
        break
    fi
    if curl -fs --max-time 2 "$url/" -o index.html; then
        grep -Fq spotDL index.html
        curl -fs --max-time 5 "$url/assets/datastar.js" -o datastar.js
        test -s datastar.js
        printf '%s\n' 'The bundled web server returned the spotDL page and JavaScript.'
        exit 0
    fi
    sleep 1
done
cat server.log >&2
exit 1
