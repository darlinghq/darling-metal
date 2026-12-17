#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Darling Developers
# SPDX-License-Identifier: MPL-2.0

"""Build the MetalKit MTKModel guest test using an existing Darling build."""
import argparse
import pathlib
import shlex
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("build", type=pathlib.Path)
parser.add_argument("output", type=pathlib.Path)
parser.add_argument("--metalkit", type=pathlib.Path, default=None)
parser.add_argument("--modelio", type=pathlib.Path, default=None)
parser.add_argument("--modelio-inc", type=pathlib.Path, default=None)
args = parser.parse_args()

build = args.build.resolve()
output = args.output.resolve()
output.parent.mkdir(parents=True, exist_ok=True)
repo = pathlib.Path(__file__).resolve().parents[2]

commands = subprocess.check_output(
    ["ninja", "-C", str(build), "-t", "commands", "src/external/metal/MetalKit"], text=True
).splitlines()
command = next(c for c in commands if " -c " in c and "/MTKModel.m" in c)
original = shlex.split(command)
compile_args = []
index = 0
while index < len(original):
    value = original[index]
    if value in ("-o", "-c", "-MT", "-MF"):
        index += 2
        continue
    if value in ("-MD", "-MMD"):
        index += 1
        continue
    compile_args.append(value)
    index += 1
if compile_args and compile_args[0].endswith("ccache"):
    compile_args.pop(0)

inc_flags = ["-I", str(repo / "include")]
if args.modelio_inc:
    inc_flags += ["-I", str(args.modelio_inc.resolve())]

source = pathlib.Path(__file__).with_name("main.m").resolve()
obj = output.with_suffix(".o")
subprocess.run(
    [compile_args[0], *inc_flags, *compile_args[1:], "-c", str(source), "-o", str(obj)],
    cwd=build,
    check=True,
)

link_command = next(c for c in commands if "-shared" in c and " -o src/external/metal/MetalKit " in c)
maps = [a for a in shlex.split(link_command) if "-dylib_file," in a]
target = compile_args[compile_args.index("-target") + 1]
linker = build / "src/external/cctools-port/cctools/ld64/src" / (target + "-ld")
metalkit_lib = str(args.metalkit.resolve()) if args.metalkit else "src/external/metal/MetalKit"
modelio_lib = str(args.modelio.resolve()) if args.modelio else "src/frameworks/ModelIO/ModelIO"
libraries = [
    metalkit_lib,
    modelio_lib,
    "src/external/metal/Metal",
    "src/external/foundation/Foundation",
    "src/external/objc4/runtime/libobjc.A.dylib",
    "src/external/libsystem/libSystem.B.dylib",
]
subprocess.run(
    [compile_args[0], "-target", target, "-nostdlib", "-fuse-ld=" + str(linker),
     "-Wl,-Z", "-Wl,-sdk_version,11.0", "-Wl,-platform_version,macos,11.0,11.0",
     *maps, "-o", str(output), str(obj), *libraries],
    cwd=build,
    check=True,
)
adhoc = build / "src/buildtools/adhoc-sign"
subprocess.run([str(adhoc), "--identifier=metalkit-model-test", str(output)], check=True)
