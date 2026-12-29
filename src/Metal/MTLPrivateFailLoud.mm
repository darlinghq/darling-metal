// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLAccelerationStructureGeometryDescriptor.h>
#import <Metal/MTLDefines.h>
#include <stdio.h>
#include <stdlib.h>

// Private Metal functions with no public documentation (Rung 6); calls fail loud
// instead of returning invented values.
#define MTL_FAIL_LOUD(name) \
	MTL_EXTERN MTL_EXPORT void name(void) \
	{ \
		fprintf(stderr, "Metal: " #name " is not implemented\n"); \
		abort(); \
	}

MTL_FAIL_LOUD(MTLDataTypeGetComponentCount)
MTL_FAIL_LOUD(MTLDataTypeGetComponentType)
MTL_FAIL_LOUD(MTLDataTypeGetSize)
MTL_FAIL_LOUD(MTLGetTextureLevelInfoForDevice)
MTL_FAIL_LOUD(MTLGetTextureLevelInfoForDeviceWithOptions)
MTL_FAIL_LOUD(MTLRangeAllocatorAllocate)
MTL_FAIL_LOUD(MTLRangeAllocatorDeallocate)
MTL_FAIL_LOUD(MTLRangeAllocatorDestroy)
MTL_FAIL_LOUD(MTLRangeAllocatorGetMaxFreeSize)
MTL_FAIL_LOUD(MTLRangeAllocatorInit)
MTL_FAIL_LOUD(MTLTextureTypeString)

// C++ linkage matches the exported Itanium ABI symbol _Z22MTLAttributeFormatSize18MTLAttributeFormat.
MTL_EXPORT void MTLAttributeFormatSize(enum MTLAttributeFormat format)
{
	(void)format;
	fprintf(stderr, "Metal: MTLAttributeFormatSize is not implemented\n");
	abort();
}
