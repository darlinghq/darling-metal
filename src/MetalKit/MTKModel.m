// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <MetalKit/MTKModel.h>
#import <Metal/stubs.h>
#include <stdarg.h>

const MTKModelError MTKModelErrorDomain = @"MTKModelErrorDomain";
const MTKModelError MTKModelErrorKey = @"MTKModelErrorKey";

enum {
	kMTKMaxVertexAttributes = 31,
	kMTKMaxVertexBuffers = 31,
};

typedef struct {
	MTLVertexFormat metal;
	MDLVertexFormat modelIO;
} MTKVertexFormatMapping;

static const MTKVertexFormatMapping kMTKVertexFormatMap[] = {
	{ MTLVertexFormatUChar, MDLVertexFormatUChar },
	{ MTLVertexFormatUChar2, MDLVertexFormatUChar2 },
	{ MTLVertexFormatUChar3, MDLVertexFormatUChar3 },
	{ MTLVertexFormatUChar4, MDLVertexFormatUChar4 },

	{ MTLVertexFormatChar, MDLVertexFormatChar },
	{ MTLVertexFormatChar2, MDLVertexFormatChar2 },
	{ MTLVertexFormatChar3, MDLVertexFormatChar3 },
	{ MTLVertexFormatChar4, MDLVertexFormatChar4 },

	{ MTLVertexFormatUCharNormalized, MDLVertexFormatUCharNormalized },
	{ MTLVertexFormatUChar2Normalized, MDLVertexFormatUChar2Normalized },
	{ MTLVertexFormatUChar3Normalized, MDLVertexFormatUChar3Normalized },
	{ MTLVertexFormatUChar4Normalized, MDLVertexFormatUChar4Normalized },

	{ MTLVertexFormatCharNormalized, MDLVertexFormatCharNormalized },
	{ MTLVertexFormatChar2Normalized, MDLVertexFormatChar2Normalized },
	{ MTLVertexFormatChar3Normalized, MDLVertexFormatChar3Normalized },
	{ MTLVertexFormatChar4Normalized, MDLVertexFormatChar4Normalized },

	{ MTLVertexFormatUShort, MDLVertexFormatUShort },
	{ MTLVertexFormatUShort2, MDLVertexFormatUShort2 },
	{ MTLVertexFormatUShort3, MDLVertexFormatUShort3 },
	{ MTLVertexFormatUShort4, MDLVertexFormatUShort4 },

	{ MTLVertexFormatShort, MDLVertexFormatShort },
	{ MTLVertexFormatShort2, MDLVertexFormatShort2 },
	{ MTLVertexFormatShort3, MDLVertexFormatShort3 },
	{ MTLVertexFormatShort4, MDLVertexFormatShort4 },

	{ MTLVertexFormatUShortNormalized, MDLVertexFormatUShortNormalized },
	{ MTLVertexFormatUShort2Normalized, MDLVertexFormatUShort2Normalized },
	{ MTLVertexFormatUShort3Normalized, MDLVertexFormatUShort3Normalized },
	{ MTLVertexFormatUShort4Normalized, MDLVertexFormatUShort4Normalized },

	{ MTLVertexFormatShortNormalized, MDLVertexFormatShortNormalized },
	{ MTLVertexFormatShort2Normalized, MDLVertexFormatShort2Normalized },
	{ MTLVertexFormatShort3Normalized, MDLVertexFormatShort3Normalized },
	{ MTLVertexFormatShort4Normalized, MDLVertexFormatShort4Normalized },

	{ MTLVertexFormatHalf, MDLVertexFormatHalf },
	{ MTLVertexFormatHalf2, MDLVertexFormatHalf2 },
	{ MTLVertexFormatHalf3, MDLVertexFormatHalf3 },
	{ MTLVertexFormatHalf4, MDLVertexFormatHalf4 },

	{ MTLVertexFormatFloat, MDLVertexFormatFloat },
	{ MTLVertexFormatFloat2, MDLVertexFormatFloat2 },
	{ MTLVertexFormatFloat3, MDLVertexFormatFloat3 },
	{ MTLVertexFormatFloat4, MDLVertexFormatFloat4 },

	{ MTLVertexFormatInt, MDLVertexFormatInt },
	{ MTLVertexFormatInt2, MDLVertexFormatInt2 },
	{ MTLVertexFormatInt3, MDLVertexFormatInt3 },
	{ MTLVertexFormatInt4, MDLVertexFormatInt4 },

	{ MTLVertexFormatUInt, MDLVertexFormatUInt },
	{ MTLVertexFormatUInt2, MDLVertexFormatUInt2 },
	{ MTLVertexFormatUInt3, MDLVertexFormatUInt3 },
	{ MTLVertexFormatUInt4, MDLVertexFormatUInt4 },

	{ MTLVertexFormatInt1010102Normalized, MDLVertexFormatInt1010102Normalized },
	{ MTLVertexFormatUInt1010102Normalized, MDLVertexFormatUInt1010102Normalized },
};

__attribute__((visibility("hidden")))
static void MTKModelSetError(NSError** error, NSString* format, ...)
{
	if (error == NULL) {
		return;
	}
	va_list args;
	va_start(args, format);
	NSString* description = [[[NSString alloc] initWithFormat: format arguments: args] autorelease];
	va_end(args);

	*error = [NSError errorWithDomain: MTKModelErrorDomain
	                             code: 0
	                         userInfo: @{
		NSLocalizedDescriptionKey: description,
		MTKModelErrorKey: description,
	}];
}

MDLVertexFormat MTKModelIOVertexFormatFromMetal(MTLVertexFormat vertexFormat)
{
	for (size_t i = 0; i < sizeof(kMTKVertexFormatMap) / sizeof(*kMTKVertexFormatMap); i++) {
		if (kMTKVertexFormatMap[i].metal == vertexFormat) {
			return kMTKVertexFormatMap[i].modelIO;
		}
	}
	return MDLVertexFormatInvalid;
}

MTLVertexFormat MTKMetalVertexFormatFromModelIO(MDLVertexFormat vertexFormat)
{
	for (size_t i = 0; i < sizeof(kMTKVertexFormatMap) / sizeof(*kMTKVertexFormatMap); i++) {
		if (kMTKVertexFormatMap[i].modelIO == vertexFormat) {
			return kMTKVertexFormatMap[i].metal;
		}
	}
	return MTLVertexFormatInvalid;
}

MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetal(MTLVertexDescriptor* metalDescriptor)
{
	return MTKModelIOVertexDescriptorFromMetalWithError(metalDescriptor, NULL);
}

MDLVertexDescriptor* MTKModelIOVertexDescriptorFromMetalWithError(MTLVertexDescriptor* metalDescriptor, NSError** error)
{
	MDLVertexDescriptor* result = [[[MDLVertexDescriptor alloc] init] autorelease];
	if (metalDescriptor == nil) {
		MTKModelSetError(error, @"MTKModelIOVertexDescriptorFromMetal: metalDescriptor is nil");
		return result;
	}

	NSInteger lastAttributeIndex = -1;
	for (NSUInteger i = 0; i < kMTKMaxVertexAttributes; i++) {
		MTLVertexAttributeDescriptor* attr = metalDescriptor.attributes[i];
		if (attr.format == MTLVertexFormatInvalid) {
			continue;
		}
		if (MTKModelIOVertexFormatFromMetal(attr.format) == MDLVertexFormatInvalid) {
			MTKModelSetError(error, @"MTKModelIOVertexDescriptorFromMetal: unsupported MTLVertexFormat %lu at attribute %lu",
			                 (unsigned long)attr.format, (unsigned long)i);
			return result;
		}
		if (attr.bufferIndex >= kMTKMaxVertexBuffers) {
			MTKModelSetError(error, @"MTKModelIOVertexDescriptorFromMetal: bufferIndex %lu exceeds maximum (%u) at attribute %lu",
			                 (unsigned long)attr.bufferIndex, kMTKMaxVertexBuffers - 1, (unsigned long)i);
			return result;
		}
		lastAttributeIndex = (NSInteger)i;
	}

	NSInteger lastLayoutIndex = -1;
	for (NSUInteger i = 0; i < kMTKMaxVertexBuffers; i++) {
		if (metalDescriptor.layouts[i].stride != 0) {
			lastLayoutIndex = (NSInteger)i;
		}
	}

	NSMutableArray<MDLVertexAttribute*>* mdlAttributes = [NSMutableArray array];
	for (NSInteger i = 0; i <= lastAttributeIndex; i++) {
		MTLVertexAttributeDescriptor* mtlAttr = metalDescriptor.attributes[(NSUInteger)i];
		MDLVertexAttribute* mdlAttr = [[MDLVertexAttribute alloc] init];
		mdlAttr.name = @"";
		mdlAttr.format = MTKModelIOVertexFormatFromMetal(mtlAttr.format);
		mdlAttr.offset = mtlAttr.offset;
		mdlAttr.bufferIndex = mtlAttr.bufferIndex;
		[mdlAttributes addObject: mdlAttr];
		[mdlAttr release];
	}

	NSMutableArray<MDLVertexBufferLayout*>* mdlLayouts = [NSMutableArray array];
	for (NSInteger i = 0; i <= lastLayoutIndex; i++) {
		MTLVertexBufferLayoutDescriptor* mtlLayout = metalDescriptor.layouts[(NSUInteger)i];
		MDLVertexBufferLayout* mdlLayout = [[MDLVertexBufferLayout alloc] init];
		mdlLayout.stride = mtlLayout.stride;
		[mdlLayouts addObject: mdlLayout];
		[mdlLayout release];
	}

	result.attributes = mdlAttributes;
	result.layouts = mdlLayouts;
	return result;
}

MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIO(MDLVertexDescriptor* modelIODescriptor)
{
	return MTKMetalVertexDescriptorFromModelIOWithError(modelIODescriptor, NULL);
}

MTLVertexDescriptor* MTKMetalVertexDescriptorFromModelIOWithError(MDLVertexDescriptor* modelIODescriptor, NSError** error)
{
	if (modelIODescriptor == nil) {
		MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: modelIODescriptor is nil");
		return nil;
	}

	MTLVertexDescriptor* result = [MTLVertexDescriptor vertexDescriptor];

	NSArray<MDLVertexAttribute*>* mdlAttributes = modelIODescriptor.attributes;
	for (NSUInteger i = 0; i < mdlAttributes.count; i++) {
		MDLVertexAttribute* mdlAttr = mdlAttributes[i];
		if (mdlAttr.format == MDLVertexFormatInvalid) {
			continue;
		}
		if (i >= kMTKMaxVertexAttributes) {
			MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: attribute index %lu exceeds maximum (%u)",
			                 (unsigned long)i, kMTKMaxVertexAttributes - 1);
			return nil;
		}
		if (mdlAttr.bufferIndex >= kMTKMaxVertexBuffers) {
			MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: bufferIndex %lu exceeds maximum (%u) at attribute %lu",
			                 (unsigned long)mdlAttr.bufferIndex, kMTKMaxVertexBuffers - 1, (unsigned long)i);
			return nil;
		}
		MTLVertexFormat mtlFormat = MTKMetalVertexFormatFromModelIO(mdlAttr.format);
		if (mtlFormat == MTLVertexFormatInvalid) {
			MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: unsupported MDLVertexFormat 0x%lx at attribute %lu",
			                 (unsigned long)mdlAttr.format, (unsigned long)i);
			return nil;
		}
		MTLVertexAttributeDescriptor* mtlAttr = result.attributes[i];
		mtlAttr.format = mtlFormat;
		mtlAttr.offset = mdlAttr.offset;
		mtlAttr.bufferIndex = mdlAttr.bufferIndex;
	}

	NSArray<MDLVertexBufferLayout*>* mdlLayouts = modelIODescriptor.layouts;
	for (NSUInteger i = 0; i < mdlLayouts.count; i++) {
		MDLVertexBufferLayout* mdlLayout = mdlLayouts[i];
		if (mdlLayout.stride == 0) {
			continue;
		}
		if (i >= kMTKMaxVertexBuffers) {
			MTKModelSetError(error, @"MTKMetalVertexDescriptorFromModelIO: layout index %lu exceeds maximum (%u)",
			                 (unsigned long)i, kMTKMaxVertexBuffers - 1);
			return nil;
		}
		result.layouts[i].stride = mdlLayout.stride;
	}

	return result;
}

#pragma clang diagnostic ignored "-Wincomplete-implementation"

@implementation MTKMeshBufferAllocator

MTL_UNSUPPORTED_CLASS

@end

@implementation MTKMeshBuffer

MTL_UNSUPPORTED_CLASS

@end

@implementation MTKSubmesh

MTL_UNSUPPORTED_CLASS

@end

@implementation MTKMesh

MTL_UNSUPPORTED_CLASS

@end
