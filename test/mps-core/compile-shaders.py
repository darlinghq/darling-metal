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


def compile_shader(entry, text, includes=()):
    metal = output / (entry + ".metal")
    module = output / (entry + ".spv")
    reflection = output / (entry + ".json")
    metal.write_text(text)
    include_args = [arg for path in includes for arg in ("-I", str(path))]
    subprocess.run([compiler, *include_args, "--entry-point", entry, "-V",
                    "--reflect", str(reflection), "-o", str(module), str(metal)], check=True)
    data = json.loads(reflection.read_text())
    assert data["reflection_version"] == 2
    function, = data["entry_points"]
    assert function["stage"] == "compute" and function["name"] == entry
    assert not function["embedded_samplers"]
    with (output / (entry + ".bindings")).open("w") as bindings:
        flags = function.get("texture_flags")
        if flags:
            print(flags["push_constant_offset"], flags["push_constant_size"], flags["null_mask_offset"],
                  flags["srgb_write_mask_offset"], file=bindings)
        else:
            print(0, 0, 0, 0, file=bindings)
        for binding in function["bindings"]:
            assert binding["descriptor"]["set"] == 0
            kind = binding["kind"]
            assert kind in ("Buffer", "Texture")
            print(kind, binding["metal_index"], binding["descriptor"]["binding"],
                  binding.get("texture_access", "Sample"), file=bindings)
        for constant in function.get("function_constants", ()):
            assert constant["type"] == "uint"
            print("Constant", constant["name"], constant["index"], constant["spec_id"],
                  constant["defined_spec_id"], file=bindings)


compile_shader("darling_mps_matrix_multiply", shader("matrix-multiply"))
compile_shader("mps_predicate_dispatch", shader("predicate"))
transfer = shader("ndarray-transfer")
compile_shader("mps_ndarray_transfer", transfer)
image = transfer + shader("ndarray-image")
for direction in ("from", "to"):
    for layout in ("2d", "array"):
        compile_shader(f"mps_ndarray_{direction}_{layout}", image)
compile_shader("kernelTypesProbe", Path(__file__).with_name("kernel-types.metal").read_text(),
               includes=(sources.parent.parent / "include/MetalPerformanceShaders",))
compile_shader("functionIndicesProbe", Path(__file__).with_name("kernel-types.metal").read_text(),
               includes=(sources.parent.parent / "include/MetalPerformanceShaders",))
