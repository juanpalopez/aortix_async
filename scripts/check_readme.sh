#!/bin/sh
# Builds and runs the README's program in a new package that fetches this repository's last commit.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
dir=$(mktemp -d)
pid=
trap '[ -z "$pid" ] || kill "$pid" 2>/dev/null || true; rm -rf "$dir"' EXIT
rev=$(git -C "$repo" rev-parse HEAD)
toolchain=$(sed -nE 's/^ *toolchain: "([^"]+)".*/\1/p' "$repo/workspace.blood")
all=Clock,Fs,Net,Process,Scheduler,Stdio
export BLOOD_PKG_ALLOW_LOCAL=1

cd "$dir"
printf 'Package {\n    name: "hello"\n    entry: "hello.main"\n    toolchain: "%s"\n}\n' "$toolchain" > package.blood
awk '/^```blood$/ { on = 1; next } /^```$/ { on = 0 } on' "$repo/README.md" > main.ablood
grep -q 'aortix_async.serve<Handler>' main.ablood

# These two lines are the README's own.
sed -n 's/^blood pkg add github:\(pichxyaponn.*\|juanpalopez\/cardio.*\)/blood pkg add github:\1/p' "$repo/README.md" > add.sh
test "$(wc -l < add.sh)" -eq 2
caps=$all sh -eu add.sh
rm add.sh
blood pkg add "file://$repo" --name aortix_async --rev "$rev" --caps "$all"

cardio-await build hello.main -o hello
./hello &
pid=$!
n=0
until [ "$(curl -s localhost:3000/ || true)" = hello ]; do
    n=$((n + 1))
    [ "$n" -lt 50 ] || { echo "the server does not answer" >&2; exit 1; }
    sleep 0.1
done
[ "$(curl -s localhost:3000/users/7)" = "user 7" ]
kill -TERM "$pid"
wait "$pid"
pid=
echo "ok: the README's program works"
