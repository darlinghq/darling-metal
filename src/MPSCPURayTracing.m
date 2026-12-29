// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Foundation/Foundation.h>
#import <Metal/stubs.h>

// Private CPU raytracing classes. GUESS: NSObject superclass and empty placeholder
// interface; unimplemented selectors fail loud via MTL_UNSUPPORTED_CLASS.
@interface MPSCPUAccelerationStructure : NSObject
@end

@implementation MPSCPUAccelerationStructure
MTL_UNSUPPORTED_CLASS
@end

@interface MPSCPUAccelerationStructureTriangleGeometryDescriptor : NSObject
@end

@implementation MPSCPUAccelerationStructureTriangleGeometryDescriptor
MTL_UNSUPPORTED_CLASS
@end

@interface MPSCPUPrimitiveAccelerationStructureDescriptor : NSObject
@end

@implementation MPSCPUPrimitiveAccelerationStructureDescriptor
MTL_UNSUPPORTED_CLASS
@end

@interface MPSCPURayIntersector : NSObject
@end

@implementation MPSCPURayIntersector
MTL_UNSUPPORTED_CLASS
@end
