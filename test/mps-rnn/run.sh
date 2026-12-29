# Copyright (C) 2026 Lubos Dolezel
# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

set -eu
test_dir=$(cd "$(dirname "$0")" && pwd)
source_dir=$(cd "$test_dir/../.." && pwd)
output_dir=$1
compiler=$2
indium_build=$3
shift 3
mkdir -p "$output_dir"

python3 "$test_dir/compile-shaders.py" "$source_dir/src/mps" "$output_dir" "$compiler"
"${CXX:-clang++}" -std=c++17 -O2 -pthread -I"$source_dir/include" -I"$source_dir/deps/indium/include" \
    "$test_dir/main.cpp" -L"$indium_build" -Wl,-rpath,"$indium_build" -lindium -o "$output_dir/mps-rnn"
"$output_dir/mps-rnn" "$output_dir" "$@"
