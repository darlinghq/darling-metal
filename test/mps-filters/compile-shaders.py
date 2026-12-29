# Copyright (C) 2026 Lubos Dolezel
# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

import ast
import json
from pathlib import Path
import re
import subprocess
import sys

sources, output, compiler = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]


def contents(file):
    return "".join(ast.literal_eval(line.strip()) for line in file.read_text().splitlines()
                   if line.lstrip().startswith('"'))


def compile_shader(entry, metal):
    module = output / (entry + ".spv")
    reflection = output / (entry + ".json")
    subprocess.run([compiler, "--entry-point", entry, "-V", "--reflect", str(reflection),
                    "-o", str(module), str(metal)], check=True)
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


def kernels():
    for path in sorted(sources.glob("filter-*.metal.inc")):
        name = path.name.removesuffix(".metal.inc")
        if name == "filter-region":
            continue
        if name == "filter-copy":
            prelude = contents(sources / "ndarray-transfer.metal.inc")
        elif name == "filter-guided":
            prelude = ""
        elif name == "filter-keypoint":
            prelude = "#include <metal_stdlib>\nusing namespace metal;\n"
        else:
            prelude = contents(sources / "filter-region.metal.inc")
        code = prelude + contents(path)
        metal = output / (name + ".metal")
        metal.write_text(code)
        for entry in re.findall(r"^kernel void (\w+)", contents(path), re.M):
            compile_shader(entry, metal)
            yield entry


(output / "entries").write_text("\n".join(kernels()) + "\n")
