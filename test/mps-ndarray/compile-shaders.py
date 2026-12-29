# Copyright (C) 2026 Lubos Dolezel
# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

import ast
import json
from pathlib import Path
import subprocess
import sys

sources, output, compiler = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]


def shader(name):
    lines = (sources / (name + ".metal.inc")).read_text().splitlines()
    return "".join(ast.literal_eval(line.strip()) for line in lines if line.lstrip().startswith('"'))


common = shader("ndarray-transfer") + shader("ndarray-kernel")
kernels = {
    "indexed": shader("ndarray-indexed"),
    "gather_buckets": shader("ndarray-indexed"),
    "arithmetic": shader("ndarray-arithmetic"),
    "product_dense": shader("ndarray-arithmetic") + shader("ndarray-product-blocked"),
    "product_quantized": shader("ndarray-arithmetic") + shader("ndarray-product-blocked"),
    "broadcast_add": "#define NDARRAY_BENCHMARK_ROWS 1\n" + Path(__file__).with_name("broadcast.metal").read_text(),
}
for variant, source in kernels.items():
    entry = "mps_ndarray_" + variant
    metal = output / (entry + ".metal")
    module = output / (entry + ".spv")
    reflection = output / (entry + ".json")
    metal.write_text(common + source)
    subprocess.run([compiler, "--entry-point", entry, "--mask-grid-size", "-V", "--reflect", str(reflection),
                    "-o", str(module), str(metal)], check=True)
    subprocess.run(["spirv-val", "--target-env", "vulkan1.3", str(module)], check=True)
    function, = json.loads(reflection.read_text())["entry_points"]
    assert function["stage"] == "compute" and function["name"] == entry
    with (output / (entry + ".bindings")).open("w") as bindings:
        for binding in function["bindings"]:
            assert binding["descriptor"]["set"] == 0 and binding["kind"] == "Buffer"
            print(binding["metal_index"], binding["descriptor"]["binding"], file=bindings)
