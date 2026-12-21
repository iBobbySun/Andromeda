#!/bin/sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUT_DIR="${TMPDIR:-/tmp}/andromeda-roothelper-tests"
mkdir -p "$OUT_DIR"

clang -fobjc-arc -framework Foundation -Wall -Wextra -Werror \
	-I"$ROOT_DIR/RootHelper" \
	"$ROOT_DIR/RootHelper/RHSchedulerMath.m" \
	"$ROOT_DIR/RootHelper/RHRouteMath.m" \
	"$ROOT_DIR/RootHelperTests/main.m" \
	-o "$OUT_DIR/roothelper_tests"

exec "$OUT_DIR/roothelper_tests" \
	"$ROOT_DIR/TestVectors/schedule_candidates.json" \
	"$ROOT_DIR/TestVectors/route_interpolation.json"
