# syntax=docker/dockerfile:1
#
# ============================================================
# TITLE: BURC Launchpad
# DESCRIPTION: Base Docker image for BURC Launchpad
# AUTHOR: Cole H. Shaigec
# DATE: Fall 2026
# MAINTAINERS: Boston University Robotics Club
#
# USAGE:
#   make <command>
#
# NOTES:
#   The project Makefile provides a predefined Docker interface for this project.
#   Where possible, use the Makefile interface instead of direct Docker invocations.
# ============================================================

FROM ros:lyrical-ros-base-resolute

SHELL ["/bin/bash", "-c"]

WORKDIR /workspace

# Copy uv from its pinned upstream image.
COPY --from=ghcr.io/astral-sh/uv:0.12.19 \
    /uv /uvx /usr/local/bin/

# Centrally managed Python development tools.
# Use the ROS-compatible system Python; do not download another interpreter.
ENV UV_TOOL_DIR="/opt/burc/tools" \
    UV_TOOL_BIN_DIR="/usr/local/bin" \
    UV_PYTHON_DOWNLOADS="never"

# System Node.js replaces the much larger bundled nodejs_wheel.
# Include C++ development and debugging tools in the same APT layer.
#
# Normalize version-suffixed LLVM executables to provide a stable
# toolchain interface across downstream BURC projects.
#
# Downstream Makefiles, CI pipelines, IDE integrations, and
# diagnostic scripts should invoke clang-format and clang-tidy
# without specifying an LLVM version.
#
# LLVM version selection remains the responsibility of Launchpad.
# Update the package names and symbolic links together when
# upgrading LLVM.
#
# Do not revert LLVM below 22 -- a V22 patch removed checks
# on third-party code. Older versions are up to 99% slower and 
# introduce tens of thousands of superfluous warnings.
# 
# Launchpad provides protocol-agnostic CAN development 
# infrastructure through SocketCAN headers, CAN utilities, 
# and network interface management tools.
#
# Application-specific CAN protocol implementations remain
# the responsibility of downstream projects.
#
# CAN interface availability depends on the runtime kernel
# and is not guaranteed by the Launchpad image.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        nodejs \
        libgtest-dev \
        libgmock-dev \
        clang-format-22 \
        clang-tidy-22 \
        gdb \
        can-utils \
        iproute2 \
        linux-libc-dev \
    && ln -sf /usr/bin/clang-format-22 /usr/local/bin/clang-format \
    && ln -sf /usr/bin/clang-tidy-22 /usr/local/bin/clang-tidy \
    && ln -sf /usr/bin/run-clang-tidy-22 /usr/local/bin/run-clang-tidy \
    && rm -rf /var/lib/apt/lists/*

# Install pinned development tools.
# Pyright uses system Node.js rather than the bundled Node.js wheel.
RUN uv tool install --python /usr/bin/python3 pyright==1.1.414 \
    && uv tool install --python /usr/bin/python3 ruff==0.16.9 \
    && uv tool install --python /usr/bin/python3 pytest==9.1.1

# Execute centrally managed pytest using the downstream
# project's Python interpreter and ROS execution environment.
COPY --chmod=755 \
    ./scripts/launchpad-pytest.sh \
    /usr/local/bin/launchpad-pytest

# Verify the standardized environment.
COPY --chmod=755 \
    ./scripts/verify-platform.sh \
    /usr/local/bin/verify-platform.sh

RUN source "/opt/ros/${ROS_DISTRO}/setup.bash" \
    && /usr/local/bin/verify-platform.sh

CMD ["bash"]