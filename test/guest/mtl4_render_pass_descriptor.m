// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MTL4RenderPassDescriptor: its defaults, resetting the depth and stencil attachments, custom sample positions and
// copies. Needs no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface Subclass : MTL4RenderPassDescriptor
@end
@implementation Subclass
@end

int main(void) {
    @autoreleasepool {
        MTL4RenderPassDescriptor *pass = [[[MTL4RenderPassDescriptor alloc] init] autorelease];
        CHECK(pass.colorAttachments != nil && pass.colorAttachments[0].loadAction == MTLLoadActionDontCare,
              "colour attachments");
        CHECK(pass.depthAttachment.clearDepth == 1.0 && pass.stencilAttachment.clearStencil == 0, "depth and stencil");
        CHECK(pass.renderTargetArrayLength == 0 && pass.renderTargetWidth == 0 && pass.renderTargetHeight == 0, "target sizes");
        CHECK(pass.imageblockSampleLength == 0 && pass.threadgroupMemoryLength == 0 && pass.tileWidth == 0 &&
              pass.tileHeight == 0 && pass.defaultRasterSampleCount == 0, "lengths, tiles and sample count");
        CHECK(!pass.supportColorAttachmentMapping && pass.visibilityResultType == MTLVisibilityResultTypeReset &&
              pass.visibilityResultBuffer == nil && pass.rasterizationRateMap == nil, "mapping, visibility and rate map");
        CHECK([pass getSamplePositions:NULL count:0] == 0, "no sample positions");

        pass.depthAttachment.clearDepth = 0.5;
        pass.depthAttachment = nil;
        pass.stencilAttachment.clearStencil = 3;
        pass.stencilAttachment = nil;
        CHECK(pass.depthAttachment.clearDepth == 1.0 && pass.stencilAttachment.clearStencil == 0, "nil resets an attachment");

        const MTLSamplePosition positions[2] = { { 0.25f, 0.25f }, { 0.75f, 0.75f } };
        [pass setSamplePositions:positions count:2];
        MTLSamplePosition read[2] = { { 0, 0 }, { 0, 0 } };
        CHECK([pass getSamplePositions:read count:1] == 2 && read[0].x == 0, "too small a destination is left alone");
        CHECK([pass getSamplePositions:read count:2] == 2 && read[1].x == 0.75f && read[0].y == 0.25f, "sample positions");

        pass.colorAttachments[1].loadAction = MTLLoadActionClear;
        pass.depthAttachment.clearDepth = 0.25;
        pass.stencilAttachment.clearStencil = 7;
        pass.renderTargetArrayLength = 2;
        pass.renderTargetWidth = 64;
        pass.renderTargetHeight = 32;
        pass.imageblockSampleLength = 4;
        pass.threadgroupMemoryLength = 16;
        pass.tileWidth = 8;
        pass.tileHeight = 8;
        pass.defaultRasterSampleCount = 2;
        pass.supportColorAttachmentMapping = YES;
        pass.visibilityResultType = MTLVisibilityResultTypeAccumulate;
        MTL4RenderPassDescriptor *copy = [[pass copy] autorelease];
        pass.colorAttachments[1].loadAction = MTLLoadActionLoad;
        pass.depthAttachment.clearDepth = 0;
        [pass setSamplePositions:NULL count:0];
        CHECK([pass getSamplePositions:read count:2] == 0, "a count of 0 disables the positions");
        CHECK(copy != pass && copy.colorAttachments[1].loadAction == MTLLoadActionClear &&
              copy.depthAttachment.clearDepth == 0.25 && copy.stencilAttachment.clearStencil == 7, "copied attachments");
        CHECK(copy.renderTargetArrayLength == 2 && copy.renderTargetWidth == 64 && copy.renderTargetHeight == 32 &&
              copy.imageblockSampleLength == 4 && copy.threadgroupMemoryLength == 16 && copy.tileWidth == 8 &&
              copy.tileHeight == 8 && copy.defaultRasterSampleCount == 2, "copied sizes");
        CHECK(copy.supportColorAttachmentMapping && copy.visibilityResultType == MTLVisibilityResultTypeAccumulate &&
              [copy getSamplePositions:read count:2] == 2 && read[0].x == 0.25f, "copied mapping and positions");

        Subclass *subclass = [[[Subclass alloc] init] autorelease];
        subclass.renderTargetWidth = 7;
        MTL4RenderPassDescriptor *duplicate = [[subclass copy] autorelease];
        CHECK([duplicate isKindOfClass:[Subclass class]] && duplicate != subclass && duplicate.renderTargetWidth == 7,
              "a copy of a subclass has its class and the base properties");
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
