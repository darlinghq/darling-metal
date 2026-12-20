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
| 8 | `command` data, 40 bytes | Not decoded. One exact sample was `04000000280000000200000007000000` followed by 24 zero bytes. This is insufficient to name the four nonzero 32-bit words. |
| 13 | `iosurface` Mach send right and `command` data, 48 bytes; three rights were observed in one boot | Not decoded. Three payloads were identical except for their third 32-bit word (3, 6, and 7): `0c00000030000000<ref>00000052055000b60400003e0a0000010000000100010001000000` followed by 12 zero bytes. Values 1206 and 2622 occur in the payload, but the trace alone does not prove their meaning. |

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

## Remaining clean-room work

Capture independently generated samples for buffer, texture, pipeline, command submission, and completion traffic.
Each serialized payload needs multiple controlled inputs before assigning field meanings. Only then can replay call
the corresponding public Metal resource and encoder APIs and make command completion expose rendered IOSurface data.
