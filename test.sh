#!/usr/bin/env bash
cd "$(dirname "$0")"
source ./script/setup.sh

./build-debug.sh -Xswiftc -warnings-as-errors
./swift-test.sh

./.debug/aerofractal -h > /dev/null
./.debug/aerofractal --help > /dev/null
./.debug/aerofractal -v | grep -q "1.0.0 SNAPSHOT"
./.debug/aerofractal --version | grep -q "1.0.0 SNAPSHOT"

./lint.sh
./generate.sh
./script/check-uncommitted-files.sh

echo
echo "✅ All tests have passed successfully"
