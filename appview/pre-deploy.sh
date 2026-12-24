#!/bin/sh
set -eu

cd /app
if [ "${1:-}" != startup ]; then
    /app/cli --env prod ping
fi

# A successful command is not enough: confirm this database reached the newest
# migration shipped in the image before allowing the new server to start.
latest=
for path in migrations/*.up.sql; do
    [ -f "$path" ] || { printf 'no migrations found in /app/migrations\n' >&2; exit 1; }
    name=${path##*/}
    version=${name%%_*}
    case "$version" in
        ''|*[!0-9]*) printf 'invalid migration filename: %s\n' "$name" >&2; exit 1 ;;
    esac
    if [ -z "$latest" ] || [ "$version" -gt "$latest" ]; then
        latest=$version
    fi
done
expected="version=$(expr "$latest" + 0) dirty=false"
actual=$(/app/cli --env prod migrate status)
case "$actual" in
    'no migrations applied') current=0 ;;
    version=*' dirty=false') current=${actual#version=}; current=${current%% *} ;;
    *) printf 'Unsafe migration status: %s\n' "$actual" >&2; exit 1 ;;
esac
# Render runs pre-deploy alongside the old consumer. Only the disk-backed
# replacement can safely switch source tokens and rename the shared tables.
if [ "$current" -lt 157 ]; then
    if [ "${1:-}" != startup ]; then
        printf 'Deferring index migrations until singleton startup (%s)\n' "$actual"
        exit 0
    fi
    /app/cli --env prod ping
elif [ "${1:-}" = startup ] && [ "$actual" != "$expected" ]; then
    printf 'Expected pre-deploy to reach %s, got %s\n' "$expected" "$actual" >&2
    exit 1
fi
if [ "$current" -lt "$latest" ]; then
    /app/cli --env prod migrate up
    actual=$(/app/cli --env prod migrate status)
fi
if [ "$actual" != "$expected" ]; then
    printf 'migration status %s, expected %s\n' "$actual" "$expected" >&2
    exit 1
fi
printf 'migration status: %s\n' "$actual"
