#!/usr/bin/env bash
# Run the add-on's run.sh against a fake Supervisor, to prove it survives a cold boot.
#
# The bug this guards: on a Home Assistant reboot the add-on can start before the
# Mosquitto app is up, the Supervisor's /services/mqtt answers with nothing, and the
# wrapper used to exit 1 immediately. Nothing restarted it. The fix is a bounded wait
# for the broker. This script exercises that wait with a curl stub that fails the
# first few times, which is exactly the shape of the real race.
#
#   ./tests/test_run_sh_retry.sh          # all cases
#
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADDON_DIR="$(dirname "$HERE")"
RUN_SH="$ADDON_DIR/shark2mqtt/run.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0

ok()   { printf '  ok   %s\n' "$1"; pass=$((pass + 1)); }
bad()  { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }

# --- fixtures -------------------------------------------------------------

mkdir -p "$WORK/bin" "$WORK/data"

cat > "$WORK/data/options.json" <<'JSON'
{
  "shark_username": "test@example.com",
  "shark_password": "not-a-real-password",
  "shark_region": "us",
  "use_supervisor_mqtt_service": true,
  "mqtt_host": "",
  "mqtt_port": 1883,
  "mqtt_prefix": "shark2mqtt",
  "poll_interval": 300,
  "poll_interval_active": 20,
  "log_level": "INFO"
}
JSON

# python stub: the wrapper's job is done once it execs the app, so exit cleanly.
cat > "$WORK/bin/python" <<'SH'
#!/usr/bin/env bash
echo "FAKE-APP-STARTED"
exit 0
SH

# Xvfb stub: the wrapper backgrounds it and kills it on exit.
cat > "$WORK/bin/Xvfb" <<'SH'
#!/usr/bin/env bash
exec sleep 60
SH

chmod +x "$WORK/bin/python" "$WORK/bin/Xvfb"

# curl stub: counts calls in $CURL_COUNTER, answers empty until $CURL_FAILS is spent.
cat > "$WORK/bin/curl" <<'SH'
#!/usr/bin/env bash
count=0
[ -f "$CURL_COUNTER" ] && count="$(cat "$CURL_COUNTER")"
count=$((count + 1))
echo "$count" > "$CURL_COUNTER"
if [ "$count" -le "${CURL_FAILS:-0}" ]; then
  exit 22
fi
cat <<'JSON'
{"result":"ok","data":{"host":"core-mosquitto","port":1883,"username":"addons","password":"secret"}}
JSON
SH
chmod +x "$WORK/bin/curl"

run_wrapper() {   # $1 = how many curl calls fail first
  export CURL_COUNTER="$WORK/counter.$$"
  rm -f "$CURL_COUNTER"
  CURL_FAILS="$1" \
  CONFIG_PATH="$WORK/data/options.json" \
  SUPERVISOR_TOKEN="fake-token" \
  MQTT_SERVICE_RETRY_DELAY="0.05" \
  PATH="$WORK/bin:$PATH" \
  bash "$RUN_SH" 2>&1
}

# --- case 1: broker is ready immediately (the normal path) ----------------

out="$(run_wrapper 0)"
if printf '%s' "$out" | grep -q "MQTT service details loaded from Supervisor"; then
  ok "ready broker: details loaded"
else
  bad "ready broker: details not loaded"; printf '%s\n' "$out" | tail -5
fi
if printf '%s' "$out" | grep -q "FAKE-APP-STARTED"; then
  ok "ready broker: app started"
else
  bad "ready broker: app never started"
fi
if printf '%s' "$out" | grep -q "waited up to\|not available yet"; then
  bad "ready broker: should not have waited"
else
  ok "ready broker: no pointless wait"
fi

# --- case 2: broker appears late (the cold-boot race) ---------------------

out="$(run_wrapper 3)"
if printf '%s' "$out" | grep -q "MQTT service not available yet"; then
  ok "late broker: logged the wait"
else
  bad "late broker: did not log the wait"
fi
if printf '%s' "$out" | grep -q "MQTT service details loaded from Supervisor"; then
  ok "late broker: recovered and loaded details"
else
  bad "late broker: never recovered"; printf '%s\n' "$out" | tail -8
fi
if printf '%s' "$out" | grep -q "FAKE-APP-STARTED"; then
  ok "late broker: app started after the wait"
else
  bad "late broker: app never started"
fi

# --- case 3: broker never appears, manual settings present ---------------

python3 - "$WORK/data/options.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["mqtt_host"] = "manual-broker"
json.dump(d, open(p, "w"), indent=2)
PY

out="$(CURL_FAILS=0 run_wrapper 999)"
rm -rf "$WORK/bin/curl"; cat > "$WORK/bin/curl" <<'SH'
#!/usr/bin/env bash
exit 7
SH
chmod +x "$WORK/bin/curl"
out="$(run_wrapper 5)"
if printf '%s' "$out" | grep -q "falling back to manual MQTT settings"; then
  ok "dead supervisor: falls back instead of dying"
else
  bad "dead supervisor: no fallback message"; printf '%s\n' "$out" | tail -8
fi
if printf '%s' "$out" | grep -q "MQTT broker: manual-broker"; then
  ok "dead supervisor: used the manual broker"
else
  bad "dead supervisor: manual broker ignored"
fi
if printf '%s' "$out" | grep -q "FAKE-APP-STARTED"; then
  ok "dead supervisor: app still started"
else
  bad "dead supervisor: app never started"
fi

# --- case 4: nothing configured at all -> loud non-zero exit -------------

python3 - "$WORK/data/options.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p))
d["mqtt_host"] = ""
json.dump(d, open(p, "w"), indent=2)
PY

rm -f "$WORK/bin/curl"; cat > "$WORK/bin/curl" <<'SH'
#!/usr/bin/env bash
exit 7
SH
chmod +x "$WORK/bin/curl"

set +e
out="$(run_wrapper 5)"
rc=$?
set -e
if [ "$rc" -ne 0 ]; then
  ok "no broker anywhere: exits non-zero (watchdog can act)"
else
  bad "no broker anywhere: exited 0, watchdog would never restart it"
fi
if printf '%s' "$out" | grep -q "No MQTT broker"; then
  ok "no broker anywhere: says why"
else
  bad "no broker anywhere: silent about the reason"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
