# Copyright (C) 2026 Lubos Dolezel
# SPDX-FileCopyrightText: 2026 Lubos Dolezel
# SPDX-License-Identifier: MPL-2.0

"""Compile the MSL strings used by the matrix kernels and validate their modules."""

import os
import ast
from pathlib import Path
import runpy
import subprocess
import sys

core = Path(__file__).resolve().parents[1] / "mps-core"
fixture = runpy.run_path(str(core / "compile-shaders.py"))
shader = fixture["shader"]
compile_shader = fixture["compile_shader"]
shared = Path(sys.argv[1]) / "matrix-compute.metal.inc"
expanded = subprocess.check_output([os.environ.get("CC", "clang"), "-E", "-P", "-x", "c", str(shared)], text=True)
common = "".join(ast.literal_eval(line.strip()) for line in expanded.splitlines() if line.lstrip().startswith('"'))
for source, entries in {
    "matrix-products": ("product",),
    "matrix-reductions": ("softmax", "topk"),
    "matrix-factorization": ("factor", "solve"),
    "matrix-layers": ("activation", "fully_connected"),
    "matrix-combination": ("copy", "sum"),
    "matrix-random": ("philox", "mtgp32"),
}.items():
    text = common
    if source in ("matrix-layers", "matrix-combination"):
        text += shader("cnn-activation")
    text += shader(source)
    for entry in entries:
        compile_shader("mps_matrix_" + entry, text)
    metal = Path(sys.argv[2]) / (source + ".metal")
    metal.write_text(text)
    subprocess.run([sys.argv[3], "--mask-grid-size", "-V", "-o", str(metal.with_suffix(".spv")), str(metal)], check=True)

blocked = shader("matrix-product-blocked")
compile_shader("mps_matrix_product_blocked", blocked)
metal = Path(sys.argv[2]) / "matrix-product-blocked.metal"
metal.write_text(blocked)
subprocess.run([sys.argv[3], "--mask-grid-size", "-V", "-o", str(metal.with_suffix(".spv")), str(metal)], check=True)
