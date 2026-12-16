#!/bin/sh
# Runs the chess app in a browser: builds the Flutter web app, compiles the Java engine plus its
# small web server, then serves both at http://localhost:8080 (change with PORT=...).
#   ./run-web.sh              build everything and start
#   ./run-web.sh --no-build   skip the Flutter build (reuse app/build/web)
# Only this computer can connect, unless you set HOST: HOST=0.0.0.0 ./run-web.sh lets other
# devices on your network in, to play a friend with "Play online".
set -e
cd "$(dirname "$0")"
port="${PORT:-8080}"
host="${HOST:-}"

if [ "$1" != "--no-build" ]; then
  (cd app && flutter pub get && flutter build web)
fi

out=engine/build/server-classes
rm -rf "$out" && mkdir -p "$out"
javac --release 11 -d "$out" $(find engine/src/main/java engine/src/server/java -name '*.java')
exec java -cp "$out" com.insidechess.server.WebServer "$port" app/build/web "$host"
