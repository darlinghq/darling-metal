// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0
//
// MTL4ArgumentTableDescriptor: its defaults and copies. Needs no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

@interface Subclass : MTL4ArgumentTableDescriptor
@end
@implementation Subclass
@end

int main(void) {
    @autoreleasepool {
        MTL4ArgumentTableDescriptor *table = [[[MTL4ArgumentTableDescriptor alloc] init] autorelease];
        CHECK(table.maxBufferBindCount == 0 && table.maxTextureBindCount == 0 && table.maxSamplerStateBindCount == 0,
              "no binding slots by default");
        CHECK(!table.initializeBindings && !table.supportAttributeStrides && table.label == nil, "flags and label");

        NSMutableString *label = [NSMutableString stringWithString:@"table"];
        table.maxBufferBindCount = 31;
        table.maxTextureBindCount = 128;
        table.maxSamplerStateBindCount = 16;
        table.initializeBindings = YES;
        table.supportAttributeStrides = YES;
        table.label = label;
        [label appendString:@" changed"];
        MTL4ArgumentTableDescriptor *copy = [[table copy] autorelease];
        table.maxBufferBindCount = 1;
        CHECK(copy != table && copy.maxBufferBindCount == 31 && copy.maxTextureBindCount == 128 &&
              copy.maxSamplerStateBindCount == 16, "a copy keeps the counts");
        CHECK(copy.initializeBindings && copy.supportAttributeStrides && [copy.label isEqualToString:@"table"],
              "a copy keeps the flags and the label");

        Subclass *subclass = [[[Subclass alloc] init] autorelease];
        subclass.maxBufferBindCount = 7;
        MTL4ArgumentTableDescriptor *duplicate = [[subclass copy] autorelease];
        CHECK([duplicate isKindOfClass:[Subclass class]] && duplicate != subclass && duplicate.maxBufferBindCount == 7,
              "a copy of a subclass has its class and the base properties");
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
