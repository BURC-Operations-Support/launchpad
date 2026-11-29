#!/usr/bin/env bash

# ============================================================
# TITLE: BURC Launchpad Pytest Launcher
# DESCRIPTION: Execute centrally managed pytest using the
#              project Python interpreter.
# AUTHOR: Cole H. Shaigec
# DATE: November 2026
# MAINTAINERS: Boston University Robotics Club
# ============================================================

set -euo pipefail

PROJECT_PYTHON="/opt/venv/bin/python"
PROJECT_VENV_CONFIG="/opt/venv/pyvenv.cfg"
PYTEST_PYTHON="/opt/burc/tools/pytest/bin/python"

if [[ ! -x "$PROJECT_PYTHON" ]]; then
    printf '[FAIL] Project Python environment unavailable.\n' >&2
    exit 1
fi

if [[ ! -r "$PROJECT_VENV_CONFIG" ]] || ! awk -F= '
    tolower($1) ~ /^[[:space:]]*include-system-site-packages[[:space:]]*$/ {
        enabled = (tolower($2) ~ /^[[:space:]]*true[[:space:]]*$/ && NF == 2)
    }
    END { exit !enabled }
' "$PROJECT_VENV_CONFIG"; then
    printf '%s\n' \
        '[FAIL] Launchpad requires system site-packages in /opt/venv for ROS Python packages and pytest plugins.' \
        'Recreate the project environment with: uv venv --python /usr/bin/python3 --system-site-packages /opt/venv' >&2
    exit 1
fi

if [[ ! -x "$PYTEST_PYTHON" ]]; then
    printf '[FAIL] Launchpad pytest environment unavailable.\n' >&2
    exit 1
fi

# Determine the centrally managed pytest package location
# without hardcoding the Python minor version.
PYTEST_SITE_PACKAGES="$(
    "$PYTEST_PYTHON" -c \
        'import sysconfig; print(sysconfig.get_path("purelib"))'
)"

# Expose centrally managed pytest to the project interpreter
# while preserving the ROS underlay and workspace overlay.
export PYTHONPATH="${PYTEST_SITE_PACKAGES}${PYTHONPATH:+:$PYTHONPATH}"

exec "$PROJECT_PYTHON" -m pytest "$@"
