// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <objc/runtime.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        const struct { const char *name, *parent; const char **selectors; } cases[] = {
#include "mps_filters_api.inc"
        };
        unsigned failures = 0;
        for (NSUInteger i = 0; i < sizeof(cases) / sizeof(*cases); i++) {
            Class cls = NSClassFromString([NSString stringWithUTF8String:cases[i].name]);
            if (!cls || class_getSuperclass(cls) != objc_getClass(cases[i].parent)) {
                fprintf(stderr, "FAIL %s superclass %s\n", cases[i].name, cases[i].parent);
                failures++;
                continue;
            }
#if !__OBJC2__
            continue; // macOS has no 32-bit MetalPerformanceShaders, so only the names exist here
#endif
            for (const char **item = cases[i].selectors; *item; item++) {
                SEL selector = sel_registerName(*item + 1);
                Method method = **item == '-' ? class_getInstanceMethod(cls, selector) : class_getClassMethod(cls, selector);
                if (!method) {
                    fprintf(stderr, "FAIL %s %s\n", cases[i].name, *item);
                    failures++;
                }
            }
        }
        printf("%s MPS image filter surface\n", failures ? "FAIL" : "PASS");
        return failures != 0;
    }
}
