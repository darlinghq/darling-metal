<!-- SPDX-FileCopyrightText: 2026 Darling Developers -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# MetalKit MTKModel regression test

Standalone guest test covering:
- `MTKModelErrorDomain`, `MTKModelErrorKey`, and `MTLBufferLayoutStrideDynamic`
- `MTKModelIOVertexFormatFromMetal` / `MTKMetalVertexFormatFromModelIO`
- `MTKModelIOVertexDescriptorFromMetalWithError` / `MTKMetalVertexDescriptorFromModelIOWithError`
- `MTKMeshBufferAllocator`, zone sub-allocation, `MTKMeshBuffer` fill/map/copy
- `MTKMesh` and `MTKSubmesh` validation, 8-bit index widening, and `+newMeshesFromAsset:device:sourceMeshes:error:`

Build against a Darling build tree:

```sh
python3 test/metalkit-model/build.py "$BUILD" "$SCRATCH/metalkit-model-test" \
  --metalkit "$CANDIDATE/MetalKit" --modelio "$MODELIO" --modelio-inc "$MODELIO_INC"
```
