#!/bin/sh
set -eu

cd "$(dirname "$0")"
exec ./cli --env prod launch-plus backfill "$@"
