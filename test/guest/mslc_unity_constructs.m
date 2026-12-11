// Copyright (C) 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0
// MSL source with constructs that Unity's shader translator writes for macOS compiles at run time
// (-newLibraryWithSource:options:error:) and its entry points can be looked up:
//  - a struct member that is an array (a matrix uniform: float4 m[4]);
//  - [[color(n)]] where n is an element of a constexpr integer array (the colour-index remap table);
//  - a parenthesised expression that starts with a functional cast, as in the discard test
//    if ((int(flag) * int(0xffffffffu)) != 0);
//  - the fragment derivatives dfdx and dfdy.
// Exits 77 when there is no Metal device.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void compile(id<MTLDevice> device, const char* name, NSString* source, NSString* entry) {
	NSError* error = nil;
	id<MTLLibrary> library = [device newLibraryWithSource: source options: nil error: &error];
	if (!library) {
		printf("FAIL %s: %s\n", name, error ? [[error localizedDescription] UTF8String] : "no error");
		failures++;
		return;
	}
	id<MTLFunction> function = [library newFunctionWithName: entry];
	if (!function) {
		printf("FAIL %s: no function %s\n", name, [entry UTF8String]);
		failures++;
	}
	[function release];
	[library release];
}

int main(void) {
	@autoreleasepool {
		id<MTLDevice> device = MTLCreateSystemDefaultDevice();
		if (!device) {
			printf("no Metal device\n");
			return 77;
		}

		compile(device, "struct array member", @
			"#include <metal_stdlib>\n"
			"using namespace metal;\n"
			"struct VGlobals_Type\n"
			"{\n"
			"    float4 hlslcc_mtx4x4unity_ObjectToWorld[4];\n"
			"    float4 hlslcc_mtx4x4unity_MatrixVP[4];\n"
			"};\n"
			"struct Mtl_VertexIn\n"
			"{\n"
			"    float4 POSITION0 [[ attribute(0) ]] ;\n"
			"};\n"
			"struct Mtl_VertexOut\n"
			"{\n"
			"    float4 mtl_Position [[ position ]];\n"
			"};\n"
			"vertex Mtl_VertexOut xlatMtlMain(\n"
			"    constant VGlobals_Type& VGlobals [[ buffer(0) ]],\n"
			"    Mtl_VertexIn input [[ stage_in ]])\n"
			"{\n"
			"    Mtl_VertexOut output;\n"
			"    float4 u_xlat0 = input.POSITION0.yyyy * VGlobals.hlslcc_mtx4x4unity_ObjectToWorld[1];\n"
			"    output.mtl_Position = fma(VGlobals.hlslcc_mtx4x4unity_MatrixVP[3], u_xlat0.wwww, u_xlat0);\n"
			"    return output;\n"
			"}\n", @"xlatMtlMain");

		compile(device, "colour index from a constexpr array", @
			"#include <metal_stdlib>\n"
			"using namespace metal;\n"
			"#ifndef XLT_REMAP_O\n"
			"	#define XLT_REMAP_O {0, 1, 2, 3, 4, 5, 6, 7}\n"
			"#endif\n"
			"constexpr constant uint xlt_remap_o[] = XLT_REMAP_O;\n"
			"struct Mtl_FragmentOut\n"
			"{\n"
			"    float4 SV_Target0 [[ color(xlt_remap_o[0]) ]];\n"
			"};\n"
			"fragment Mtl_FragmentOut xlatMtlMain()\n"
			"{\n"
			"    Mtl_FragmentOut output;\n"
			"    output.SV_Target0 = float4(1.0, 0.0, 1.0, 1.0);\n"
			"    return output;\n"
			"}\n", @"xlatMtlMain");

		compile(device, "parenthesis opening with a functional cast", @
			"#include <metal_stdlib>\n"
			"using namespace metal;\n"
			"struct FGlobals_Type { float _Cutoff; };\n"
			"struct Mtl_FragmentIn { float2 TEXCOORD0 [[ user(TEXCOORD0) ]] ; };\n"
			"struct Mtl_FragmentOut { float4 SV_Target0 [[ color(0) ]]; };\n"
			"fragment Mtl_FragmentOut xlatMtlMain(\n"
			"    constant FGlobals_Type& FGlobals [[ buffer(0) ]],\n"
			"    Mtl_FragmentIn input [[ stage_in ]])\n"
			"{\n"
			"    Mtl_FragmentOut output;\n"
			"    bool u_xlatb0 = input.TEXCOORD0.x < FGlobals._Cutoff;\n"
			"    if((int(u_xlatb0) * int(0xffffffffu))!=0){discard_fragment();}\n"
			"    output.SV_Target0 = float4(input.TEXCOORD0, 0.0, 1.0);\n"
			"    return output;\n"
			"}\n", @"xlatMtlMain");

		compile(device, "dfdx and dfdy", @
			"#include <metal_stdlib>\n"
			"using namespace metal;\n"
			"struct Mtl_FragmentIn { float2 TEXCOORD0 [[ user(TEXCOORD0) ]] ; };\n"
			"struct Mtl_FragmentOut { float4 SV_Target0 [[ color(0) ]]; };\n"
			"fragment Mtl_FragmentOut xlatMtlMain(Mtl_FragmentIn input [[ stage_in ]])\n"
			"{\n"
			"    Mtl_FragmentOut output;\n"
			"    float2 dx = dfdx(input.TEXCOORD0);\n"
			"    float2 dy = dfdy(input.TEXCOORD0);\n"
			"    output.SV_Target0 = float4(dx, dy);\n"
			"    return output;\n"
			"}\n", @"xlatMtlMain");

		[device release];
	}
	if (failures) {
		printf("%d failure(s)\n", failures);
		return 1;
	}
	printf("ALL PASSED\n");
	return 0;
}
