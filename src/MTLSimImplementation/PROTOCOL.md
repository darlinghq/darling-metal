<!-- SPDX-FileCopyrightText: 2026 Lubos Dolezel -->
<!-- SPDX-License-Identifier: MPL-2.0 -->

# MTLSimImplementation protocol inventory

Copyright (C) 2026 Lubos Dolezel

This inventory separates messages observed on Darling from documentation used only as a clue. Apple binary code was
not read or disassembled. The observed traffic came from the stock iOS 26.5 simulated device (Xcode 26.5 iOS Simulator
SDK) talking to Darling's `MTLSimImplementation` through the Simulator render host, from controlled samples that
change one property at a time, and from a black-box probe of the macOS 26.7.3 host framework through its public entry
point. Call-hierarchy facts come from debugger backtraces (who called whom) of the simulated client only.

## Handshake and object references

The framework entry point can receive a listener. Its events include an XPC connection object for a client, followed
by XPC dictionary requests on that client connection. A client opens a main connection (type 0), then reconnects with
the returned `processRef` as types 1 and 2. All three share one application context and host `MTLDevice`.

The client always asks for `version=1`. The macOS 26.7.3 host framework answers `version=10` for every requested
version (black-box probe), and the simulated device only sends pipeline records to a host that answers 10. A
version-10 client lets the host name its objects:

- message 7 (queue) has no `commandQueueRef`; the host allocates one and returns it as `commandQueueRef`;
- message 1 (buffer) sends `bufferIndex=0`; the host allocates a reference and returns it as `bufferRef`;
- messages 8 and 13 (textures), 15 (functions) and the pipeline operations of message 12 carry a zero reference; the
  client takes the new reference from the first eight bytes (little endian) of the reply's `replyData`. With an empty
  reply the client's object creation returns nil without an error. This was why render and compute pipelines were
  nil: the functions they were made from never got a reference. Replies of 8, 32 and 256 bytes all worked.

A pipeline operation (11 and 14) that fails is answered with `replyData` too: a zero word, the word 1, and the reason as
a NUL-terminated string that is padded to a multiple of four bytes. The macOS 27.3 host answered this way, with the text
"Unexpected error", to pipelines of functions that it did not know (black-box probe with our own containers). The client
makes an NSError of it, and calls the completion handler of an asynchronous request. After an empty reply, it does not
call the handler.

At device creation a version-10 client sends message 12 operation 37 (`25000000 0c000000 00000000`) on the main
connection. The reply is `replyData` with four 64-bit limits: the width, height and depth of maxThreadsPerThreadgroup and
maxThreadgroupMemoryLength. A visionOS 26.5 simulated device was given replies in which one word at a time was 320: the
property of that word read 320 and the other three read 0. With larger values it reports at most 512 threads for each
dimension and 16384 bytes. The macOS 26.7.3 host answered a black-box probe with 32 zero bytes; answered like that, the
simulated device reports limits of zero.

## Messages observed on Darling

| Message | Observed request | Handling |
| --- | --- | --- |
| 0 | `version=1`, `connectionType` 0/1/2, `processRef` (0 on the first main connection) | Create or find the context; reply version 10, the process reference, the registry ID and feature profile 0. |
| 1 | `length`, `bufferIndex`, `options`, `sharedMem` | Map the shared memory and wrap it in a no-copy host buffer. `bufferIndex=0` gets a host-allocated `bufferRef`. A private buffer (`options` 32, `MTLResourceStorageModePrivate`) comes without `sharedMem`; the host allocates its memory. |
| 6 | `commandQueue`, `commandBufferRef`, `segments` (array of data) | Replay the segments into a host command buffer (see below), then send 100 and 101 on the same connection. Sent without a reply; the simulated client sends it from `-[MTLSimCommandQueue submitCommandBuffers:count:]` on the queue's dispatch queue. |
| 7 | `maxCommandBufferCount` | Create a host queue; reply `commandQueueRef`. |
| 8 | 44-byte record, operation 1 | Texture; reply `replyData` with the reference. The low four bits of the word at 12 are the `MTLTextureType` (1D, 3D and multisample textures use the same record). Multisample textures are made private. Record: `01000000 2c000000 <ref> <type, usage, 16-bit pixel format> <width> <height> <depth> <16-bit mipmaps, 16-bit samples> <16-bit array length, 16-bit resource options> 0 0`. The resource options of a private texture are 0x20 (`MTLResourceStorageModePrivate`). |
| 8 | 40-byte record, operation 4 | Depth-stencil state; reply `replyData` with the reference. Record: `04000000 28000000 <ref> <flags> <front: packed, read mask, write mask> <back: the same>`. The flags hold the depth compare function (bits 0-2), `depthWriteEnabled` (bit 3) and whether the front (bit 4) and back (bit 5) face stencil descriptors are set. A packed stencil word holds the compare function (bits 0-2), then the stencil failure, depth failure and depth-stencil pass operations (three bits each). The default descriptor is `07000000` and zeros; system processes create it right after their queue, and RenderBox stops its process when the state is nil. The label is not sent. |
| 9 | `command`: operation 2 | replaceRegion: 32-bit texture reference at 8, region origin and size as 64-bit values from 12, then 64-bit level (60), slice (68), bytes per row (76), bytes per image (84, 0 for a 2D region) and the pixels from 92. The last row is not padded: a 450x450 upload had bytes per row 1808 and 92 + 449 * 1808 + 1800 bytes; a 4x4 RGBA upload of 16 bytes per row had 156 bytes, with eight zero bytes at 84 and the first pixel at 92. |
| 10 | `command`: 100-byte operation 5, `sharedMem` | getBytes into the shared memory: the replaceRegion fields up to 84, then bytes per image (84, 0 for a 2D read) and the byte count (92, 512 for 16x8 BGRA at 64 bytes per row). The count does not pad the last row: a 1x1 RGBA16Float read at 64 bytes per row asked for 8 bytes. Empty reply when done. |
| 12 | `command`: operation, record length, 0, descriptor length, descriptor | Operation 37 (above), 11 (compute pipeline) and 14 (render pipeline) on the type-2 connection; 7, 8 and 27 (texture views, below); 13, 28, 30 and 41 (fences and events, below); 20-24, 31 and 32 (heaps, below); 33 (minimumLinearTextureAlignmentForPixelFormat: the word at 8 is the pixel format, the reply's `replyData` is the 64-bit alignment); 38 (buffer address, below). |
| 13 | `iosurface` send right and 48-byte record | IOSurface-backed texture. The operation word is 12 from a version-1 client and 47 (`0x2f`) from a version-10 one; the fields match message 8 plus the plane at 36. A system process creates 1206x2622 BGRA surfaces this way. |
| 14 | `<op> 0c000000 <ref>` | Delete: 1000 buffer, 1001 texture, 1005 function, 1006 compute pipeline, 1007 render pipeline, 1008 queue. |
| 15 | 20-byte record and `functionIR` (`MTLB` container) | Load the container with `newLibraryWithData:` and register the named function; reply `replyData` with the reference. |

### Heaps (message 12)

Observed from a visionOS 26.5 simulated device with a program that changes one value at a time; replies with a different
number in each word showed which one a property reads. The description of a texture is the 24 bytes from the type word to
the array length and resource options of message 8's record. A size question that gets no answer leaves the client with a
size and alignment of 0: RealityKit, in backboardd of the visionOS simulator, then stopped with a division by zero.

| Operation | Record | Reply (`replyData`) |
| --- | --- | --- |
| 20 | newHeapWithDescriptor: `14000000 18000000 <ref> <64-bit size> <16-bit resource options, 16-bit heap type>` | the reference |
| 21 | newTextureWithDescriptor:(offset:) of a heap: `15000000 3c000000 <ref> <heap> <description, 24 bytes> 0 0 <1 if placed> <64-bit offset>` | the reference |
| 22 | heapTextureSizeAndAlignWithDescriptor: `16000000 28000000 <description, 24 bytes> 0 0` | 64-bit size, 64-bit alignment |
| 23 | heapBufferSizeAndAlignWithLength:options: `17000000 14000000 <64-bit length> <options>` | 64-bit size, 64-bit alignment |
| 24 | newBufferWithLength:options:(offset:) of a heap: `18000000 28000000 <ref> <heap> <64-bit length> <64-bit offset> <16-bit options, 16-bit 1 if placed> 0` | the reference |
| 31 | size, currentAllocatedSize, usedSize of a heap, one question for each: `1f000000 0c000000 <heap>` | the three numbers in this order, 64 bits each |
| 32 | maxAvailableSizeWithAlignment: `20000000 14000000 <heap> <64-bit alignment>` | the 64-bit size |

### Fences and events

| Message | Record | Meaning |
| --- | --- | --- |
| 12 | `0d000000 0c000000 <ref>` | newFence; reply: the reference |
| 12 | `1c000000 0c000000 <ref>` | newEvent and newSharedEvent alike; reply: the reference |
| 12 | `1e000000 14000000 <event> <64-bit value>` | setSignaledValue: |
| 12 | `29000000 0c000000 <event>` | signaledValue; reply: the 64-bit value |
| 14 | `f5030000 0c000000 <event>` | release of an event |
| 16 | `1d000000 18000000 <event> <1 for the first listener> <64-bit value>` | notifyListener:atValue:block:; the host's notification is not known |
| 17 | no `command`, the event in `eventRef` | newSharedEventHandle; reply: a send right in `eventPort` |
| 18 | `28000000 0c000000 <ref>`, the port of a handle in `eventPort` | newSharedEventWithHandle:; reply: the reference |
| 51 | `2d000000 1c000000 <event> <64-bit value> <64-bit milliseconds>` | waitUntilSignaledValue:timeoutMS:; reply: a 64-bit number, 0 when the time was over |

A visionOS 26.5 simulated device uses events of one process in others, and the processes are not all served by the same
render host: the clients of two hosts sent message 18 for events that one of them had made. So a port has to work in
every host process. The client reads `fatalError`, `error` and `eventPort` from a reply to message 17 (observed by logging
its calls of the XPC dictionary functions); with `eventPort` missing it makes no handle, and without a reference in the
reply to message 18 it uses event 0. It took a number that is not 0 in the reply to message 51 for YES.

### Shared textures

Message 19, `2a000000 2c000000 <ref>` and then the description of message 8 from 12, is newSharedTextureWithDescriptor:.
The client reads `iosurfaceXPCObject` (an IOSurface's XPC object) and `replyData` (the reference) from the reply, and
crashes when there is no surface. The surface is what other processes are given. A surface has one level of one image, so
the host uses its memory for such textures only. For others (the visionOS 26.5 start screen has one of 512x512 with 10
levels) the surface is only a name, which message 13 finds in the host process that made the texture, not in another.

### Pipeline descriptors (message 12)

A descriptor is a one-byte entry count followed by entries of a one-byte key, a one-byte value length and the
little-endian value. Only values that differ from their defaults are sent; offsets are relative to the descriptor.

- Operation 11, compute: key 0 is the kernel's function reference. Example `01 00 04 0a010000`. The reply is the
  reference followed by the pipeline limits. Replies of the reference and the bytes 0x01, 0x02, 0x03... gave
  threadExecutionWidth 0x06050403 (32 bits at 10) and staticThreadgroupMemoryLength 0x0e0d0c0b0a090807 (64 bits at
  14); maxTotalThreadsPerThreadgroup read 17 for a reply whose bytes 8-9 were 0x11 0x00 and 512 for 0x01 0x02, so it is
  taken as 16 bits at 8.
- Operation 14, render: 0 label offset (NUL-terminated string), 1 vertex function, 2 fragment function, 4
  rasterSampleCount, 3 offset of the vertex descriptor, 8 offset of the color attachment table, 9 depthAttachmentPixelFormat, 10 stencilAttachmentPixelFormat. The table is a 32-bit
  count followed by 32-bit offsets of each attachment's entries, relative to the table. Attachment keys: 0 index, 1
  pixel format, 2 blending enabled, 3 source RGB factor, 4 destination RGB factor. Keys 5-9 (RGB operation, alpha
  factors, alpha operation, write mask) are inferred from the order of the descriptor's properties and system
  processes' records, not confirmed one by one. Variants with stencil formats and an input primitive topology
  created pipelines; their extra keys are ignored for now. The reply is the reference.
- A vertex descriptor is a list of entries with the offsets of an attribute table (key 0) and a layout table (key 1),
  relative to the vertex descriptor. A table is a 32-bit count followed by the 32-bit offsets of its records, relative
  to the table. An attribute record has key 0 index, 1 format, 2 offset, 3 buffer index; a layout record key 0 buffer
  index, 1 step function, 2 step rate, 3 stride. Zero offsets and buffer indexes are left out, as are a per-vertex
  step function and a step rate of 1; a layout can appear once for each attribute that uses it.

A sampler (message 8, operation 3, 36 bytes) has the requested reference at 8, a packed word at 12 (bits 0-1 minification
filter, 2-3 magnification filter, 4 lodAverage, 5-7 compare function, 8-10, 12-14 and 16-18 the s, t and r address
modes, 20-21 border colour, 24-25 mip filter, 26-30 maximum anisotropy, 31 normalized coordinates),
supportArgumentBuffers at 16 and the float clamps at 20 and 24.

### Buffer addresses (message 12)

`MTLBuffer.gpuAddress` sends operation 38, a 12-byte record `26000000 0c000000 <buffer reference>`, once per call and
for private buffers too. The client returns the first eight bytes (little endian) of the reply's `replyData`; an empty
reply left it with whatever value it had (`0x4030000000000000` for shared buffers in a sample). Clients store such
addresses in buffers that shaders read as pointers, so the host answers with its own buffer's `gpuAddress`.

### Texture views (message 12)

These records are not descriptor operations: their reference fields follow the length directly. Each has the
requested reference at 8 and the base texture's reference at 12, and the reply is the view's reference. Recorded from
controlled samples in the iOS 26.5 simulated device that change one argument at a time:

- Operation 7, 20 bytes, `newTextureViewWithPixelFormat:`: the pixel format at 16. RGBA8Unorm, RGBA8Unorm_sRGB and
  R32Uint gave 70, 71 and 53.
- Operation 8, 52 bytes, `newTextureViewWithPixelFormat:textureType:levels:slices:`: the pixel format in the low and
  the texture type in the high 16 bits of the word at 16, then the level range's location (20) and length (28) and
  the slice range's location (36) and length (44) as 64-bit values. Levels {1, 2}, {2, 3} and slices {2, 1} of a
  2D-array texture appeared at those offsets; BGRA8Unorm with a 2D type was `50000200`.
- Operation 27 (`0x1b`), 56 bytes, the same call with `swizzle:`: the fields of operation 8, then the red, green, blue
  and alpha swizzles in the bytes at 52. {blue, green, red, one} was `04030201`.

### Command buffer segments (message 6)

Each `segments` element is the client's whole 64 KiB segment buffer. A segment starts with its used length and its
encoder kind (0 render, 1 compute, 2 blit, 3 an event command outside an encoder); each command that follows starts with a 32-bit opcode and its length,
header included. Observed commands (from one-variable samples):

| Kind | Opcode | Payload |
| --- | --- | --- |
| render | `0x1a` | Render pass, 584 bytes: depth attachment at 0, stencil attachment at 40, eight 60-byte color attachments from 76, render target width and height (32-bit) at 568 and 576. An attachment has the texture reference at +0, a color attachment's resolve texture reference at +4 (used with the multisample resolve store actions), the level at +8, 16-bit load and store actions at +20 and +22, and its clear value at +28 (four doubles for color, a double for depth, 32 bits for stencil). |
| render | `0x74` | setRenderPipelineState: 32-bit reference |
| render | `0x7d`, `0x6e` | set vertex / fragment buffers: first index, count, then a packed 12-byte record per buffer (32-bit reference, 64-bit offset) |
| render | `0x72` | set fragment textures: first index, count, 32-bit references |
| render | `0x82` | setViewport: six doubles |
| render | `0x83` | setViewports: 32-bit count, then six doubles per viewport |
| render | `0x75` | setScissorRect: four 64-bit values |
| render | `0x68` | setDepthStencilState: 32-bit reference (0 for nil) |
| render | `0x6b` | setCullMode: 64-bit mode |
| render | `0x01` | drawPrimitives, short form: 32-bit type, 16-bit start, 16-bit count |
| render | `0x02` | drawPrimitives with instances: 64-bit start, count and instance count, 32-bit type |
| render | `0x00` | drawPrimitives, long form: 32-bit type, 64-bit start and count |
| render | `0x03` | drawPrimitives with instances, short form: 16-bit start, count, instance count and type |
| render | `0x05`, `0x04` | drawPrimitives with a base instance: start, count, instance count, base instance (16-bit, then a 32-bit type; or 64-bit, then a 16-bit type) |
| render | `0x07`, `0x06` | drawIndexedPrimitives: 16-bit type, 16-bit index type, 32-bit index buffer reference, then index count and offset (16-bit; or 64-bit) |
| render | `0x09`, `0x08` | the same with an instance count after the offset |
| render | `0x1d` | indexed draw with base vertex and base instance, short form: the four common fields, then 16-bit offset, count, instance count, signed base vertex and base instance (the offset comes before the count here) |
| render | `0x1c` | the same, long form: 64-bit offset, count, instance count, base vertex and base instance |
| render | `0x7e`, `0x6f` | setVertexBufferOffset / setFragmentBufferOffset: 32-bit index, 64-bit offset |
| render | `0x70`, `0x7f` | setFragmentSamplerStates / setVertexSamplerStates: first index, count, references |
| render | `0x71`, `0x80` | the same with level-of-detail clamps: first index, count, then reference, minimum and maximum (floats) for each |
| render | `0x81` | setVertexTextures, as `0x72` |
| render | `0x65` | setBlendColor: four floats |
| render | `0x6c` | setDepthBias: three floats |
| render | `0x6d`, `0x73`, `0x7c` | setDepthClipMode, setFrontFacingWinding, setTriangleFillMode: 64-bit value |
| render | `0x77` | stencil reference values: 32-bit front and back |
| render | `0x76` | setScissorRects: 64-bit count, then four 64-bit values per rectangle |
| render | `0x89` | useResources: 32-bit count, 16-bit usage, 16-bit stages, then 32-bit references |
| render | `0x17` | memoryBarrierWithScope: 16-bit scope, then the stages after and before, a byte each |
| render | `0x16` | memoryBarrierWithResources: 32-bit count, 16-bit stages after and before, then 32-bit references |
| render | `0x18`, `0x19` | updateFence / waitForFence: the 32-bit fence reference, then the 32-bit stages. The reference is 0 for every fence if operation 13 was answered without one; the host then uses one fence per application. |
| render | `0x66`, `0x67` | setColorStoreAction: 32-bit action and index; setColorStoreActionOptions: 64-bit options, 32-bit index |
| render | `0x69`, `0x78` | setDepthStoreAction / setStencilStoreAction: 32-bit action (followed by four zero bytes) |
| render | `0x6a`, `0x79` | setDepthStoreActionOptions / setStencilStoreActionOptions: 64-bit options |
| render | `0x10` | drawPrimitives with an indirect buffer: 64-bit offset, 32-bit buffer reference, 32-bit type. Observed, not replayed: the host encoder has no indirect draws. |
| render | `0x11` | drawIndexedPrimitives with an indirect buffer: 16-bit type and index type, index buffer and indirect buffer references, 64-bit index buffer offset and indirect buffer offset. Observed, not replayed. |
| compute | `0xd0` | setComputePipelineState: 32-bit reference |
| compute | `0xcb` | setBuffers, as `0x7d` |
| compute | `0xca` | dispatchThreads: grid and threadgroup sizes, six 64-bit values |
| compute | `0xc8` | dispatchThreadgroups: threadgroup count and threadgroup size, six 64-bit values |
| compute | `0xce` | setTextures, as `0x72` (one texture at index 0 was `00000000 01000000 <ref>`) |
| compute | `0xd3` | setThreadgroupMemoryLength:atIndex: 64-bit length, 32-bit index (lengths 0, 16, 32, 48, 4096 and 8192 at indices 0, 1, 2, 3, 7 and 30, one call per command buffer) |
| compute | `0xcc` | setSamplerStates, as `0x70` (Core Image kernels that sample their input: one sampler at index 0 was `00000000 01000000 <ref>`) |
| compute | `0xd4`, `0xd5` | updateFence / waitForFence: 32-bit fence reference |
| blit | `0x12c` | copyFromBuffer to a texture: buffer and texture references, 64-bit offset, bytes per row, bytes per image, size (3 words of 64 bits), origin (3), 16-bit slice and level, 32-bit options |
| blit | `0x12e` | copyFromTexture to a buffer: texture and buffer references, origin, size, 64-bit offset, bytes per row, bytes per image, 16-bit slice and level, 32-bit options |
| blit | `0x12f` | copyFromTexture region: texture references, source origin, size, destination origin, 16-bit source slice, source level, destination slice, destination level |
| blit | `0x13e` | copyFromTexture slices and levels (also the whole-texture copy): texture references, 16-bit source slice and level, destination slice and level, slice count, level count |
| blit | `0x132`, `0x133` | fillBuffer (reference, 64-bit offset and length, value byte), generateMipmaps (texture reference) |
| blit | `0x135`, `0x136` | optimizeContentsForGPUAccess, optimizeContentsForCPUAccess with slice and level; nothing to replay |
| blit | `0x12d` | copyFromBuffer: 32-bit source and destination references, 64-bit source offset, destination offset, size |
| blit | `0x13c`, `0x13d` | updateFence / waitForFence: 32-bit fence reference |
| event | `0x191`, `0x190` | encodeSignalEvent / encodeWaitForEvent: 32-bit event reference, 64-bit value; a segment for each |

`setVertexBytes:` arrives as a buffer binding of a client-allocated buffer. A command with an unknown opcode is
skipped, by the length it carries, and reported once; the rest of the command buffer is replayed, except for the
dispatches that follow it in a compute segment, which could run off their data without the state it sets. A segment of an
unknown kind, a malformed command and the indirect draws (`0x10`, `0x11`) fail the command buffer with an error.

### Completion

After the replay the host sends `{messageType: 100, commandBufferRef}` and then `{messageType: 101, commandBufferRef,
startTime, endTime, status, error}` on the connection that carried message 6. The client's `waitUntilCompleted`
returns and its `status` is the reported one (4, completed, in the samples). The content of message 100 was not
observed from a real host; the client accepts it.

## Documentation clues only

The following facts are from x86sim's `docs/protocols/METAL.md` at commit
`80e1a9cea72e442dba0dbb2b0d568c026f8f1b3b`. They pointed at where to look; everything in the tables above was then
observed on Darling:

- the semantic names "resource" and "compiler" for connection types 1 and 2;
- message 6 carries `commandQueue`, `commandBufferRef` and a `segments` array with one blob per encoder; 10 reads
  texture bytes into shared memory; 12 replies with `replyData`; 100 and 101 are the submission callbacks and 101 has
  `commandBufferRef`, `startTime`, `endTime`, `status` and `error`;
- a drawable is an IOSurface-backed texture and presentation is completed by writing that IOSurface and reporting
  command-buffer completion.

## Status and remaining work

- Controlled samples: functions, compute and render pipelines (all tested descriptor variants) are created. The
  `submit` sample's message 6 is replayed, completes, and its GPU results are correct on the host: the render target
  reads back magenta, the compute output and the blit copy hold `input ^ 0x5a17c3e9`.
- The simulated client still reads zeros: its buffer pages and getBytes destinations are anonymous shared mappings, and
  a memory entry made from such a range is a snapshot under Darling, so host writes do not reach the client. That is
  a darlingserver limitation, not part of this protocol.
- Message 6 only reaches the host with libxpc that reads data objects over 16 KiB from a memory entry and message
  bodies sent out of line, as libxpc on macOS sends them.
- The short forms of a draw are used while every value fits in 16 bits. Each draw and state command above was
  observed from a sample that issues one call per command buffer.
- A render memory barrier from the fragment stage to the vertex stage fails the command buffer: the host's render
  encoder cannot order later vertex work after earlier fragment work inside a pass.
- Not decoded yet: the remaining render state, indirect draws (observed above, no host equivalent), compute and
  blit barriers, the notification of a shared event's listener (16), and messages 20 and 21.
