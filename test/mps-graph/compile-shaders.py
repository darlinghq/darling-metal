# Copyright (C) 2026 Lubos Dolezel
# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

import ast
import json
from pathlib import Path
import subprocess
import sys

source, output, compiler = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]


def shader(name):
    lines = (source / f"{name}.metal.inc").read_text().splitlines()
    return "".join(ast.literal_eval(line) for line in lines if line.startswith('"'))


def buffer_conversion():
    transfer = shader("ndarray-transfer")
    return transfer[:transfer.index("struct Layout")] + transfer[
        transfer.index("static uint loadBits"):transfer.index("static bool plainInteger")]


families = {
    "loss": (shader("cnn-image") + shader("cnn-output") + shader("cnn-loss"),
             ["nnLoss", "nnLossPartial", "nnInitialGradient"]),
    "optimizer": (buffer_conversion() + shader("nn-optimizer"), ["nnOptimizer"]),
}
for family, (text, entries) in families.items():
    metal = output / f"{family}.metal"
    metal.write_text(text)
    for entry in entries:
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
