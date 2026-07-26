# Shark2MQTT Home Assistant add-on wrapper.
#
# TEMPORARY: overlays a patched src/ (unmerged Flow_Mode / mop water flow
# level support) on top of the pinned upstream shark2mqtt image, to test
# against a real RV2820YEUS before submitting the patch upstream. This
# avoids rebuilding the whole Python+Chromium/Patchright base image from
# scratch (too heavy for constrained-disk HA hosts) — we just COPY 6
# patched .py files over the ones already baked into the upstream image.
#
# Revert to the plain `FROM ghcr.io/camsoper/shark2mqtt:${SHARK2MQTT_VERSION}`
# (no COPY overlay) once the patch lands upstream and a new tag is cut.
#
# Home Assistant writes /data/options.json in a way that may only be
# readable by root. This wrapper intentionally starts as root so it can
# read add-on options, create /tmp/.X11-unix, and persist tokens in /data.
ARG SHARK2MQTT_VERSION=1.5.4
FROM ghcr.io/camsoper/shark2mqtt:${SHARK2MQTT_VERSION}

USER root

RUN apt-get update \
    && apt-get install -y --no-install-recommends jq curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Overlay the patched source files (adurham/shark2mqtt@feature/water-flow-level)
# on top of the upstream image's existing /app/src.
COPY patched-src/const.py /app/src/const.py
COPY patched-src/shark_device.py /app/src/shark_device.py
COPY patched-src/skegox_api.py /app/src/skegox_api.py
COPY patched-src/ayla_api.py /app/src/ayla_api.py
COPY patched-src/main.py /app/src/main.py
COPY patched-src/mqtt_client.py /app/src/mqtt_client.py
RUN chown shark:shark /app/src/*.py

COPY run.sh /run.sh
RUN chmod 755 /run.sh

ENV PYTHONUNBUFFERED=1

ENTRYPOINT ["/run.sh"]
