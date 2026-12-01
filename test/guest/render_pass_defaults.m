// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
//
// The defaults of MTLRenderPassDescriptor and of its attachment descriptors, as the Metal framework
// of an Apple M2 (macOS 27.0.1) reports them: a colour attachment loads DontCare, stores Store and
// clears to opaque black (0, 0, 0, 1); depth and stencil attachments load Clear and store DontCare,
// clear depth 1 and stencil 0 with the Sample0 resolve filters; the pass-level sizes and lengths are
// 0 and the sample buffer attachments do not sample (index MTLCounterDontSample). A copy keeps the
// values that were set. Needs no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int g_failures;
#define CHECKF(cond, ...) do { if (!(cond)) { printf("FAIL %d: %s: ", __LINE__, #cond); printf(__VA_ARGS__); printf("\n"); g_failures++; } } while (0)

static void checkAttachment(const char* tag, MTLRenderPassAttachmentDescriptor* a, MTLLoadAction load, MTLStoreAction store)
{
	CHECKF(a != nil, "%s", tag);
	CHECKF(a.texture == nil && a.resolveTexture == nil, "%s: textures", tag);
	CHECKF(a.level == 0 && a.slice == 0 && a.depthPlane == 0, "%s: level %lu slice %lu depthPlane %lu", tag, (unsigned long)a.level, (unsigned long)a.slice, (unsigned long)a.depthPlane);
	CHECKF(a.resolveLevel == 0 && a.resolveSlice == 0 && a.resolveDepthPlane == 0, "%s: resolve level, slice, depth plane", tag);
	CHECKF(a.loadAction == load, "%s: loadAction %lu", tag, (unsigned long)a.loadAction);
	CHECKF(a.storeAction == store, "%s: storeAction %lu", tag, (unsigned long)a.storeAction);
	CHECKF(a.storeActionOptions == MTLStoreActionOptionNone, "%s: storeActionOptions %lu", tag, (unsigned long)a.storeActionOptions);
}

static void checkColor(const char* tag, MTLRenderPassColorAttachmentDescriptor* a)
{
	checkAttachment(tag, a, MTLLoadActionDontCare, MTLStoreActionStore);
	MTLClearColor c = a.clearColor;
	CHECKF(c.red == 0 && c.green == 0 && c.blue == 0 && c.alpha == 1, "%s: clearColor (%g, %g, %g, %g), expected (0, 0, 0, 1)", tag, c.red, c.green, c.blue, c.alpha);
}

static void checkDepth(const char* tag, MTLRenderPassDepthAttachmentDescriptor* a)
{
	checkAttachment(tag, a, MTLLoadActionClear, MTLStoreActionDontCare);
	CHECKF(a.clearDepth == 1.0, "%s: clearDepth %g", tag, a.clearDepth);
	CHECKF(a.depthResolveFilter == MTLMultisampleDepthResolveFilterSample0, "%s: depthResolveFilter %lu", tag, (unsigned long)a.depthResolveFilter);
}

static void checkStencil(const char* tag, MTLRenderPassStencilAttachmentDescriptor* a)
{
	checkAttachment(tag, a, MTLLoadActionClear, MTLStoreActionDontCare);
	CHECKF(a.clearStencil == 0, "%s: clearStencil %lu", tag, (unsigned long)a.clearStencil);
	CHECKF(a.stencilResolveFilter == MTLMultisampleStencilResolveFilterSample0, "%s: stencilResolveFilter %lu", tag, (unsigned long)a.stencilResolveFilter);
}

static void checkPass(const char* tag, MTLRenderPassDescriptor* r)
{
	CHECKF(r != nil, "%s", tag);
	for (int i = 0; i < 8; i++) {
		char t[64]; snprintf(t, sizeof t, "%s color[%d]", tag, i);
		checkColor(t, r.colorAttachments[i]);
	}
	checkDepth(tag, r.depthAttachment);
	checkStencil(tag, r.stencilAttachment);
	CHECKF(r.visibilityResultBuffer == nil, "%s: visibilityResultBuffer", tag);
	CHECKF(r.renderTargetArrayLength == 0 && r.imageblockSampleLength == 0 && r.threadgroupMemoryLength == 0, "%s: array, imageblock and threadgroup memory lengths", tag);
	CHECKF(r.tileWidth == 0 && r.tileHeight == 0 && r.defaultRasterSampleCount == 0, "%s: tile size, raster sample count", tag);
	CHECKF(r.renderTargetWidth == 0 && r.renderTargetHeight == 0, "%s: render target size", tag);
	CHECKF(r.rasterizationRateMap == nil, "%s: rasterizationRateMap", tag);
	MTLRenderPassSampleBufferAttachmentDescriptor* sb = r.sampleBufferAttachments[0];
	CHECKF(sb.sampleBuffer == nil, "%s: sampleBuffer", tag);
	CHECKF(sb.startOfVertexSampleIndex == MTLCounterDontSample && sb.endOfVertexSampleIndex == MTLCounterDontSample &&
		sb.startOfFragmentSampleIndex == MTLCounterDontSample && sb.endOfFragmentSampleIndex == MTLCounterDontSample, "%s: sample indices", tag);
}

int main(void)
{
	@autoreleasepool {
		checkPass("renderPassDescriptor", [MTLRenderPassDescriptor renderPassDescriptor]);
		checkPass("alloc init", [[[MTLRenderPassDescriptor alloc] init] autorelease]);
		checkColor("standalone color", [[[MTLRenderPassColorAttachmentDescriptor alloc] init] autorelease]);
		checkDepth("standalone depth", [[[MTLRenderPassDepthAttachmentDescriptor alloc] init] autorelease]);
		checkStencil("standalone stencil", [[[MTLRenderPassStencilAttachmentDescriptor alloc] init] autorelease]);

		MTLRenderPassDescriptor* r = [MTLRenderPassDescriptor renderPassDescriptor];
		r.colorAttachments[1].loadAction = MTLLoadActionClear;
		r.colorAttachments[1].clearColor = MTLClearColorMake(0.25, 0.5, 0.75, 0.125);
		r.depthAttachment.clearDepth = 0.25;
		r.stencilAttachment.clearStencil = 7;
		r.renderTargetArrayLength = 3;
		r.defaultRasterSampleCount = 4;
		MTLRenderPassDescriptor* c = [[r copy] autorelease];
		MTLClearColor cc = c.colorAttachments[1].clearColor;
		CHECKF(c.colorAttachments[1].loadAction == MTLLoadActionClear && cc.red == 0.25 && cc.green == 0.5 && cc.blue == 0.75 && cc.alpha == 0.125, "copy: colour attachment 1");
		CHECKF(c.depthAttachment.clearDepth == 0.25 && c.stencilAttachment.clearStencil == 7, "copy: clear depth and stencil");
		CHECKF(c.renderTargetArrayLength == 3 && c.defaultRasterSampleCount == 4, "copy: array length and raster sample count");
		checkColor("copy untouched color[0]", c.colorAttachments[0]);
	}
	if (g_failures == 0) printf("PASS\n"); else printf("FAILED (%d)\n", g_failures);
	return g_failures ? 1 : 0;
}
