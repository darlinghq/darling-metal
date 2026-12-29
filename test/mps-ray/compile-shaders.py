# Copyright (C) 2026 Lubos Dolezel
# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

import ast
import json
from pathlib import Path
import subprocess
import sys

sources, output, compiler = map(Path, sys.argv[1:])


def shader(name):
    lines = (sources / (name + ".metal.inc")).read_text().splitlines()
    return "".join(ast.literal_eval(line.strip()) for line in lines if line.lstrip().startswith('"'))


for files, entries in (
    (("ray-common", "ray-build"), ("mpsRayGather", "mpsRayGatherInstances", "mpsRayLeaves",
                                   "mpsRayLevel", "mpsRayMorton", "mpsRaySort")),
    (("ray-common", "ray-query"), ("mpsRayQuery", "mpsRayQueryTexture")),
    (("svgf",), ("mpsSVGFReproject", "mpsSVGFVariance", "mpsSVGFBilateral")),
    (("temporal-aa",), ("mpsTemporalAA",)),
):
    text = "".join(map(shader, files))
    runtime = output / (files[-1] + "-runtime.metal")
    runtime.write_text(text)
    subprocess.run([compiler, "--mask-grid-size", "-V", "-o", runtime.with_suffix(".spv"), runtime], check=True)
    for entry in entries:
        base = output / entry
        metal = base.with_suffix(".metal")
        module = base.with_suffix(".spv")
        reflection = base.with_suffix(".json")
        metal.write_text(text)
        subprocess.run([compiler, "--entry-point", entry, "-V", "--reflect", reflection, "-o", module, metal],
                       check=True)
        data = json.loads(reflection.read_text())
        assert data["reflection_version"] == 2
        function, = data["entry_points"]
        assert function["stage"] == "compute" and function["name"] == entry
        assert not function["embedded_samplers"]
        with base.with_suffix(".bindings").open("w") as bindings:
            flags = function.get("texture_flags")
            if flags:
                print(flags["push_constant_offset"], flags["push_constant_size"], flags["null_mask_offset"],
                      flags["srgb_write_mask_offset"], file=bindings)
            else:
                print(0, 0, 0, 0, file=bindings)
            for binding in function["bindings"]:
                assert binding["descriptor"]["set"] == 0 and binding["kind"] in ("Buffer", "Texture")
                print(binding["kind"], binding["metal_index"], binding["descriptor"]["binding"],
                      binding.get("texture_access", "Sample"), file=bindings)
