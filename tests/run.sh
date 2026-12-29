#!/bin/sh
# Mac 上跑 Shared 的单元测试：sh tests/run.sh
set -e
cd "$(dirname "$0")/.."
mkdir -p tests/build
clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation -framework CoreGraphics -IShared Shared/XRSGeometry.m Shared/XRSPrefs.m Shared/XRSBootGuard.m Shared/XRSReport.m Shared/XRSPush.m tests/report.m tests/main.m -o tests/build/xrstests
tests/build/xrstests
