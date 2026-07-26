# Shark2MQTT Home Assistant add-on wrapper.
#
# TEMPORARY: building from adurham/shark2mqtt@feature/water-flow-level to
# test an unmerged Flow_Mode (mop water flow level) patch against a real
# RV2820YEUS before submitting it upstream. Revert to the pinned
# ghcr.io/camsoper/shark2mqtt image once the patch lands upstream.
#
# This mirrors upstream shark2mqtt's own Dockerfile (python:3.12-slim-bookworm
# + Patchright/Chromium for the Auth0 headed-browser flow) since we're
# building from source instead of the published image, then replaces the
# entrypoint with a Home Assistant-aware run script.
#
# Home Assistant writes /data/options.json in a way that may only be
# readable by root. This wrapper intentionally starts as root so it can
# read add-on options, create /tmp/.X11-unix, and persist tokens in /data.
FROM python:3.12-slim-bookworm AS shark2mqtt-src

RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    libglib2.0-0 \
    libnss3 \
    libnspr4 \
    libdbus-1-3 \
    libatk1.0-0 \
    libatk-bridge2.0-0 \
    libcups2 \
    libdrm2 \
    libxkbcommon0 \
    libatspi2.0-0 \
    libxcomposite1 \
    libxdamage1 \
    libxext6 \
    libxfixes3 \
    libxrandr2 \
    libgbm1 \
    libpango-1.0-0 \
    libcairo2 \
    libasound2 \
    xvfb \
    xauth \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

RUN useradd -m shark \
    && mkdir -p /data \
    && chown -R shark:shark /app /data

ARG SHARK2MQTT_REPO=https://github.com/adurham/shark2mqtt.git
ARG SHARK2MQTT_REF=feature/water-flow-level
RUN git clone --depth 1 --branch "${SHARK2MQTT_REF}" "${SHARK2MQTT_REPO}" /tmp/src \
    && cp -r /tmp/src/requirements.txt /tmp/src/src /app/ \
    && chown -R shark:shark /app \
    && rm -rf /tmp/src

RUN pip install --no-cache-dir -r /app/requirements.txt

ENV PLAYWRIGHT_BROWSERS_PATH=/opt/browsers
RUN mkdir -p /opt/browsers \
    && patchright install chromium \
    && chmod -R o+rX /opt/browsers

FROM shark2mqtt-src

USER root

RUN apt-get update \
    && apt-get install -y --no-install-recommends jq curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY run.sh /run.sh
RUN chmod 755 /run.sh

ENV PYTHONUNBUFFERED=1

ENTRYPOINT ["/run.sh"]
