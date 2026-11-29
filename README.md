# BURC Launchpad

Launchpad is the centrally maintained development image for Boston University Robotics Club robotics projects. Downstream repositories consume it through `launchpad-template`. Launchpad sets the baseline for ROS 2, compilers, and shared development tools so that downstream builds, editor integrations, and CI can use the same toolchain. Downstream projects own their ROS workspace, application dependencies, project Python environment, and integration tests.

## Image architecture and version standards

The Dockerfile extends `ros:lyrical-ros-base-resolute`, keeps its ROS entrypoint, sets `/workspace` as the working directory, and defaults to Bash. It copies the `uv` and `uvx` binaries from the Astral uv image, installs OS packages through APT, and provisions isolated Python tools through uv. The final build step sources the ROS underlay and runs the platform verifier.

| Component | Platform standard |
| --- | --- |
| Ubuntu | 26.04 (Resolute) |
| ROS 2 | Lyrical, ROS Base |
| Python | 3.14, with ROS bindings importable through `/usr/bin/python3` |
| C++ toolchain | GCC 15 is the compiler baseline. The verifier checks the `gcc` major and the presence of `g++`. Downstream builds select their C++ language standard. |
| LLVM tooling | LLVM 22 for formatting and static analysis |
| Python development tools | uv 0.12.19, Ruff 0.16.9, Pyright 1.1.414, pytest 9.1.1 |

The image adds GDB, GoogleTest and GoogleMock development packages, Node.js, and CAN userspace tooling and headers. The verifier also requires the inherited build and workspace tools `gcc`, `g++`, `git`, `cmake`, `make`, `colcon`, and `rosdep`.

### Tool isolation and stable commands

uv installs Pyright, Ruff, and pytest into separate tool environments under `/opt/burc/tools` and exposes their executables in `/usr/local/bin`. The Dockerfile selects `/usr/bin/python3` for these installs and sets `UV_PYTHON_DOWNLOADS=never` to keep uv on the ROS-compatible system interpreter. Pyright uses the APT-provided Node.js runtime to avoid the larger bundled Node.js wheel.

Downstream Makefiles, CI jobs, editors, and diagnostic scripts should invoke `clang-format`, `clang-tidy`, and `run-clang-tidy` by their unversioned names. Launchpad manages the symlinks in `/usr/local/bin` to the corresponding LLVM 22 executables under `/usr/bin`. Keep LLVM at major 22 or later. The Dockerfile records that the LLVM 22 change suppresses unnecessary analysis of third-party code that had caused excessive diagnostics and long analysis runs with older releases.

### Centralized pytest

Run `launchpad-pytest` with normal pytest arguments inside a downstream container. The downstream Dockerfile must provide a virtual environment at `/opt/venv` using the ROS-compatible system Python and enabling system site-packages. Create it as `launchpad-template` does.

```sh
uv venv --python /usr/bin/python3 --system-site-packages /opt/venv
```

Source any workspace overlay needed by the tests before invoking the launcher.

The launcher uses `/opt/burc/tools/pytest/bin/python` to locate the managed pytest environment's `purelib` directory through `sysconfig`. It prepends that directory to `PYTHONPATH`, preserving existing entries for the ROS underlay and workspace overlay. It then runs `/opt/venv/bin/python -m pytest` with the supplied arguments. Test imports therefore use the project interpreter and its dependencies, while updates to the shared pytest installation come from Launchpad. The standalone `pytest` executable uses its own uv tool environment.

The launcher requires `include-system-site-packages = true` in `/opt/venv/pyvenv.cfg` and exits before starting pytest if the setting is missing or disabled. System site-packages give the project interpreter access to Ubuntu-installed dependencies such as `osrf_pycommon`, which ROS launch testing imports during automatic pytest plugin discovery.

### CAN development

Launchpad installs `can-utils`, `iproute2`, and SocketCAN userspace headers from `linux-libc-dev`. These provide protocol-independent support for developing CAN software and inspecting or exercising an available CAN interface. Downstream projects implement their own application-level protocols.

Physical CAN and virtual CAN (`vcan`) depend on the Linux kernel running the container, including the relevant SocketCAN support and drivers. Interface use also depends on network namespace visibility and runtime permissions. Validate interface setup and traffic on the intended runtime. The image verifier checks userspace tools and headers without requiring an active interface.

## Platform verification and acceptance

The image build runs [the platform verifier](scripts/verify-platform.sh) after sourcing `/opt/ros/${ROS_DISTRO}/setup.bash`. `make verify` runs the same script in a fresh container using the inherited ROS entrypoint. Acceptance requires the verifier to exit successfully after the following checks.

| Area | Checks |
| --- | --- |
| OS and ROS | OS release `VERSION_ID` is `26.04`, `ROS_DISTRO` is `lyrical`, `ros2` is available, and `/usr/bin/python3` imports `rclpy`. |
| Build tools | The required build commands and `gdb` are available, `gcc` reports major 15, and GoogleTest and GoogleMock headers exist. |
| LLVM | The stable formatting and analysis commands are available, `clang-format` and `clang-tidy` report major 22, and `run-clang-tidy` resolves to the packaged LLVM 22 runner and accepts `--help`. |
| Python | `python3` reports 3.14, uv, Ruff, Pyright, and pytest report the exact versions listed above, and `launchpad-pytest` is available. |
| CAN | `ip`, `candump`, `cansend`, `cangen`, `canplayer`, `cansniffer`, and `canbusload` are available. The `linux/can.h`, `linux/can/raw.h`, `linux/can/bcm.h`, and `linux/can/error.h` headers exist under `/usr/include`. |

Downstream acceptance covers running the launcher with the actual project environment and ROS overlay, compiling and testing the workspace, and running parallel static analysis against the project's compilation database. Projects that use CAN also need runtime interface and traffic tests.

## Local build and verification

Use Make and a running Docker engine with BuildKit support. From the repository root, run the build and verification in order.

```sh
make build && make verify
```

| Command | Behavior |
| --- | --- |
| `make` or `make help` | Lists the available targets. |
| `make build` | Builds the Dockerfile for Docker's default platform and tags the image `launchpad:dev`. |
| `make verify` | Runs the verifier in a fresh container using the local image. |
| `make check` | Builds the image, then verifies it only after a successful build, including when Make runs in parallel. |
| `make shell` | Opens Bash in a disposable container with the repository bind-mounted at `/workspace`. |
| `make clean` | Removes the selected local image. |

The Makefile accepts `IMAGE` and `DOCKER` overrides. Use the same `IMAGE` value for build, verification, and shell commands when selecting a custom tag.

## CI/CD and image publication

The [GitHub Actions workflow](.github/workflows/ci.yml) runs on pull requests and pushes to `main`. It sets up QEMU and Docker Buildx and builds for **`linux/amd64` and `linux/arm64`**. The Dockerfile verifier is part of each platform build. The workflow's verification is the build-time check. Local `make verify` adds a check in a fresh runtime container.

Pull request runs build the image with publication disabled. On pushes to `main`, the workflow authenticates to GHCR with `GITHUB_TOKEN` and publishes both platform variants under these tags.

| Image reference | Use |
| --- | --- |
| `ghcr.io/burc-operations-support/launchpad:main` | Tracks successful publications from `main`. |
| `ghcr.io/burc-operations-support/launchpad:sha-<full-commit-sha>` | Identifies a publication by its source commit. |

## Toolchain upgrades and downstream compatibility

1. **Update installation and verification together.** For a ROS or Ubuntu migration, update the base image tag and the applicable OS, ROS, Python, and GCC expectations. Check the ROS Python bindings with the new system interpreter. For uv, update the source image tag and the verifier expectation. For Ruff, Pyright, and pytest, update the install pins and corresponding version checks together.
2. **Preserve the executable interface.** For LLVM upgrades, update the APT package names, all three symlink targets, and the verifier's major version and expected runner path together. Keep the public command names stable. Preserve `launchpad-pytest` and coordinate any changes to its interpreter paths with `launchpad-template`.
3. **Validate both platforms and a representative downstream workspace.** Check the Buildx results on AMD64 and ARM64. Exercise the downstream build and test workflow, including project and ROS imports under `launchpad-pytest` and analysis against a real compilation database. Review formatter output and static analysis diagnostics after an LLVM change.
4. **Roll out the verified image deliberately.** Coordinate ROS, Python, and compiler changes with downstream maintainers. Rebuild virtual environments and compiled artifacts when their interpreter, ABI, or target architecture changes. Check downstream dependency and plugin compatibility when changing the managed pytest version. Projects that require a controlled upgrade can select the commit-specific tag or pin the published image digest for content identity.

The ROS base and uv source images are referenced by tag in the Dockerfile. APT packages are resolved from the upstream repositories at build time, and the explicit Python tool pins constrain the named tools. Rebuilding a source commit can pick up newer upstream dependencies.
