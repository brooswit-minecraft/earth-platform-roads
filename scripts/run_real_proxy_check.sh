#!/usr/bin/env bash
# Runs only the MINECRAFT-566 two-process Roads <-> overpass-cache-proxy acceptance check
# (RoadNetworkRealProxyIntegrationTest) against a local overpass-cache-proxy checkout.
#
#   scripts/run_real_proxy_check.sh /path/to/overpass-cache-proxy
#
# All data is disposable and local: a fake Overpass server inside the test JVM, the real proxy as
# a python3 subprocess on loopback, and JUnit temp dirs for every cache. No live Overpass, no
# credentials. The test skips itself when python3 or the checkout is missing, and Gradle reports a
# skip as success, so this script reads the JUnit XML and fails unless the test really ran.
#
# Needs: JDK 21, python3 on PATH, and libs/earthplatform-0.1.0-alpha.73.jar
# (scripts/build_earth_platform_dependency.sh).
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 /path/to/overpass-cache-proxy" >&2
  exit 2
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROXY_REPO="$(cd "$1" && pwd)"
TEST_CLASS=RoadNetworkRealProxyIntegrationTest
RESULTS_DIR="$REPO_ROOT/build/test-results/test"

if [ ! -d "$PROXY_REPO/overpass_cache_proxy" ]; then
  echo "error: $PROXY_REPO has no overpass_cache_proxy package; is it an overpass-cache-proxy checkout?" >&2
  exit 2
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "error: python3 is not on PATH" >&2
  exit 2
fi
if [ ! -f "$REPO_ROOT/libs/earthplatform-0.1.0-alpha.73.jar" ]; then
  echo "error: missing libs/earthplatform-0.1.0-alpha.73.jar; run scripts/build_earth_platform_dependency.sh first" >&2
  exit 2
fi

echo "roads head:  $(git -C "$REPO_ROOT" rev-parse HEAD)"
echo "proxy head:  $(git -C "$PROXY_REPO" rev-parse HEAD 2>/dev/null || echo 'not a git checkout')"

rm -f "$RESULTS_DIR"/TEST-*"$TEST_CLASS".xml
cd "$REPO_ROOT"
EARTHPLATFORMROADS_TEST_PROXY_REPO_PATH="$PROXY_REPO" \
  ./gradlew --no-daemon --console=plain test --rerun --tests "*.$TEST_CLASS"

python3 -I - "$RESULTS_DIR" "$TEST_CLASS" <<'PY'
import glob, sys
import xml.etree.ElementTree as ET

results_dir, test_class = sys.argv[1], sys.argv[2]
files = glob.glob(f"{results_dir}/TEST-*{test_class}.xml")
if len(files) != 1:
    sys.exit(f"FAIL: expected one JUnit result for {test_class}, found {len(files)}")
suite = ET.parse(files[0]).getroot()
counts = {k: int(suite.get(k, "0")) for k in ("tests", "skipped", "failures", "errors")}
for line in (suite.findtext("system-out") or "").splitlines():
    if "real two-process pair acceptance" in line:
        print(line)
if counts != {"tests": 1, "skipped": 0, "failures": 0, "errors": 0}:
    sys.exit(f"FAIL: {test_class} did not run cleanly: {counts}")
print(f"PASS: {test_class} ran (not skipped) with 0 failures")
PY
