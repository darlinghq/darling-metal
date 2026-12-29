# Copyright (C) 2026 Lubos Dolezel
# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

"""Build the same shader strings that the Objective-C encoders use."""
import os
import ast
import json
from pathlib import Path
import subprocess
import sys

source, output, compiler = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
parts = ("cnn-image", "matrix-compute", "cnn-activation", "rnn-transfer", "rnn-forward", "rnn-backward")
includes = "".join(f'#include "{name}.metal.inc"\n' for name in parts)
preprocessed = subprocess.check_output(
    [os.environ.get("CC", "clang"), "-E", "-P", "-x", "c", "-I", str(source), "-"], input=includes, text=True)
metal = output / "rnn.metal"
metal.write_text("".join(ast.literal_eval(line.strip()) for line in preprocessed.splitlines() if line.lstrip().startswith('"')))

for entry in ("rnnForward", "rnnFinish", "rnnBackStart", "rnnBackGates", "rnnBackPropagate",
              "rnnBackWeights", "rnnCombine", "rnnMatrixTransfer", "rnnImageLoad", "rnnImageStore"):
    reflection = output / f"{entry}.json"
    subprocess.run([compiler, "--entry-point", entry, "-V", "--reflect", str(reflection),
                    "-o", str(output / f"{entry}.spv"), str(metal)], check=True)
    data = json.loads(reflection.read_text())
    function, = data["entry_points"]
    assert data["reflection_version"] == 2 and function["stage"] == "compute"
    assert function["name"] == entry and not function["embedded_samplers"]
    with (output / f"{entry}.bindings").open("w") as bindings:
        flags = function.get("texture_flags", {})
        print(*(flags.get(key, 0) for key in
                ("push_constant_offset", "push_constant_size", "null_mask_offset", "srgb_write_mask_offset")),
              file=bindings)
        for binding in function["bindings"]:
            assert binding["descriptor"]["set"] == 0
            kind = binding["kind"]
            assert kind in ("Buffer", "Texture")
            print(kind, binding["metal_index"], binding["descriptor"]["binding"],
                  binding.get("texture_access", "Sample"), file=bindings)
