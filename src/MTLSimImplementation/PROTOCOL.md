# MTLSimImplementation protocol inventory

Copyright (C) 2026 Lubos Dolezel

This inventory separates messages observed on Darling from documentation used only as a clue. Apple binary code was
not read or disassembled. The observed traffic came from the stock iOS 26.5 simulated device talking to Darling's
`MTLSimImplementation` through the Simulator render host.

## Observed on Darling

The framework entry point can receive a listener. Its events include an XPC connection object for a client, followed
by XPC dictionary requests on that client connection.

| Message | Observed request | Current handling |
| --- | --- | --- |
| 0 | Main request: `version=1`, `connectionType=0`, `processRef=0`. After the new reply, types 1 and 2 reconnect with `version=1` and the returned `processRef=1`. | Create or find an application context and host `MTLDevice`; reply with version 1, a stable process reference, the device registry ID, and conservative feature profile 0. The three connections share the context. |
| 7 | `maxCommandBufferCount=64`; queue references 1, 3, and 4 occurred across traces | Create a host `MTLCommandQueue` with the requested maximum and register it under the client reference. |
| 1 | `length`, `bufferIndex`, `options`, and `sharedMem` | Map the shared memory and wrap it with a no-copy host `MTLBuffer`, retaining the XPC memory for the buffer lifetime. A 257-byte sample used reference 2, options 0, and a 4096-byte mapping whose first 257 bytes exactly matched `byte[i] = 0x31 + 17*i`. Changing only the requested length to 521 changed `length` and the initialized prefix, but not the mapping size. |
| 8 | `command` data | Decode the observed 44-byte 2D texture descriptor and create/register a host texture. Samples were `01000000 2c000000 <ref> 42034600 07000000 05000000 01000000 01000100 01000000 00000000 00000000`. Changing only width 7 to 11 changed the word at offset 16; changing only RGBA8Unorm (70) to R8Unorm (10) changed the 16-bit field at offset 14. Height is the word at 20. The word at 24 was 1; the two 16-bit values at 28 were both 1; the word at 32 was 1. Byte 13 matched usage (3 = shader read/write), and the low nibble at 12 matched 2D texture type. |
| 13 | `iosurface` Mach send right and `command` data | Decode the same descriptor plus plane and create/register an IOSurface-backed texture. The 48-byte controlled sample was `0c000000 30000000 <ref> 42055000 0d000000 09000000 01000000 01000100 01000000 00000000 00000000 00000000`. Changing only height 9 to 17 changed the word at offset 20. Format 80 is BGRA8Unorm, byte 13 was usage 5 (shader read/render target), width was 13, and plane was 0. |
| 14 | `command` data | Decode the observed 12-byte lifetime record. `e8030000 0c000000 <ref>` followed buffer lifetime (operation 1000), while `f0030000 0c000000 <ref>` followed queue lifetime (operation 1008). Remove only the matching registry entry; malformed records are ignored. |
| 15 | `command` data and `functionIR` data | Decode the observed 20-byte create-function header `0f000000 14000000 <ref> 00000000 00000000`. `functionIR` is an `MTLB` container. Controlled runs carried a 2873-byte `fragment_main` container and a 3528-byte `compute_main` container; the NAME record proves the names. Load the library through public Metal's `newLibraryWithData:error:` and register the named host function. Both captured Simulator containers translate with Iridium and create their named function through the bridge in a constructed request. |

Message 8 also occurs with other record sizes and operation words; only the 44-byte operation-1 form above is decoded.
An earlier unrelated 40-byte operation-4 sample remains insufficient to name its fields and is not accepted as a texture.

Two independent type-0 connections were observed during a boot. With the new handshake, each opened type-1 and type-2
connections using its returned process reference. Queue, object, and IOSurface-texture operations were observed on a
type-1 connection. The traces do not establish whether every request expects a reply, so that is not claimed here.

## Documentation clues only

The following facts are from x86sim's `docs/protocols/METAL.md` at commit
`80e1a9cea72e442dba0dbb2b0d568c026f8f1b3b`, not independently observed on Darling:

- the semantic names "resource" and "compiler" for the now-observed connection types 1 and 2;
- message 1 creates a buffer from XPC shared memory; 6 submits command-buffer segments; 10 reads texture bytes; 12
  is a synchronous serialized operation; 14 deletes an object; 15 creates a function; 16-21 cover notifications and
  shared events; 50 and 51 are newer object/async-operation paths; and 100/101 are submission callbacks;
- the `command` and command-buffer segment blobs are produced by MetalSerializer and contain resource descriptors and
  render, compute, blit, or event encoder streams;
- a drawable is an IOSurface-backed texture and presentation is completed by writing that IOSurface and reporting
  command-buffer completion, rather than by a separate presentation message.

These clues are not implemented unless a matching request and its behavior can be confirmed independently. The same
commit's `docs/METAL.md`, `docs/protocols/SIMFB.md`, `docs/protocols/IOSURFACE.md`, `docs/ARCHITECTURE.md`,
`docs/WORKAROUNDS.md`, and `docs/LIMITS.md` were reviewed for orientation; they supplied no additional protocol fact
treated as observed here.

## Controlled sample coverage and remaining clean-room work

The samples were built for the iOS Simulator platform with Xcode 26.5, ad-hoc signed, and invoked through
`simctl spawn booted`. Buffer and function/library-only samples passed with the stage-2 server because their simulated
client objects are usable before host replay. Plain texture, IOSurface texture, render pipeline, compute pipeline, and
submission samples failed at their first unhandled host object.

Pipeline and submission are not decoded yet. With function loading corrected, the controlled `submit` sample created
its client function objects and emitted the 2873-byte `fragment_main` and 3528-byte `compute_main` message-15 requests.
The exact captured containers also translated with the native `mtl2spv` tool and passed constructed bridge requests,
creating the named host functions. The Simulator's render and compute pipeline calls nevertheless returned nil, with
no pipeline object record after either function request. That live-client discrepancy is now the next boundary to
isolate; message 6 was not reached. Message 10 texture readback, messages 100/101 completion, render/compute/blit encoder
streams, and their one-variable deltas therefore remain documentation-only. No frame has yet been produced.
