// SPDX-FileCopyrightText: 2026 Darling Developers
// SPDX-License-Identifier: MPL-2.0

#import <Metal/MTLDataTypeInfo.h>

// QUIRK: MTLDataTypeString() and MTLDataTypeGetAlignment() are exported by Metal but not declared in any public header. The signature and
// results come from black-box observation of macOS 15.8.4 (24H322) on an Apple M1, natively (arm64) and
// under Rosetta (x86_64), with identical results. Evidence tier 2 (reproducible observation).
// Test: test/guest/data_type_info.m.
//
// MTLDataTypeString() and MTLDataTypeGetAlignment() were called for every value from 0 to 255.
// MTLDataTypeString() returns a constant string naming the MTLDataType enumerator, or "Unknown" for
// a value that is none (nil marks those below). MTLDataTypeGetAlignment() returns the alignment in
// bytes of a value of the type in a buffer, and 0 for a type with no fixed alignment (structs,
// arrays, texel formats, the wide vectors) or no type at all.
namespace {

struct DataTypeEntry {
	NSString* name;
	NSUInteger alignment;
};

const DataTypeEntry kDataTypes[] = {
	{@"MTLDataTypeNone", 0}, // 0
	{@"MTLDataTypeStruct", 0}, // 1
	{@"MTLDataTypeArray", 0}, // 2
	{@"MTLDataTypeFloat", 4}, // 3
	{@"MTLDataTypeFloat2", 8}, // 4
	{@"MTLDataTypeFloat3", 16}, // 5
	{@"MTLDataTypeFloat4", 16}, // 6
	{@"MTLDataTypeFloat2x2", 8}, // 7
	{@"MTLDataTypeFloat2x3", 16}, // 8
	{@"MTLDataTypeFloat2x4", 16}, // 9
	{@"MTLDataTypeFloat3x2", 8}, // 10
	{@"MTLDataTypeFloat3x3", 16}, // 11
	{@"MTLDataTypeFloat3x4", 16}, // 12
	{@"MTLDataTypeFloat4x2", 8}, // 13
	{@"MTLDataTypeFloat4x3", 16}, // 14
	{@"MTLDataTypeFloat4x4", 16}, // 15
	{@"MTLDataTypeHalf", 2}, // 16
	{@"MTLDataTypeHalf2", 4}, // 17
	{@"MTLDataTypeHalf3", 8}, // 18
	{@"MTLDataTypeHalf4", 8}, // 19
	{@"MTLDataTypeHalf2x2", 4}, // 20
	{@"MTLDataTypeHalf2x3", 8}, // 21
	{@"MTLDataTypeHalf2x4", 8}, // 22
	{@"MTLDataTypeHalf3x2", 4}, // 23
	{@"MTLDataTypeHalf3x3", 8}, // 24
	{@"MTLDataTypeHalf3x4", 8}, // 25
	{@"MTLDataTypeHalf4x2", 4}, // 26
	{@"MTLDataTypeHalf4x3", 8}, // 27
	{@"MTLDataTypeHalf4x4", 8}, // 28
	{@"MTLDataTypeInt", 4}, // 29
	{@"MTLDataTypeInt2", 8}, // 30
	{@"MTLDataTypeInt3", 16}, // 31
	{@"MTLDataTypeInt4", 16}, // 32
	{@"MTLDataTypeUInt", 4}, // 33
	{@"MTLDataTypeUInt2", 8}, // 34
	{@"MTLDataTypeUInt3", 16}, // 35
	{@"MTLDataTypeUInt4", 16}, // 36
	{@"MTLDataTypeShort", 2}, // 37
	{@"MTLDataTypeShort2", 4}, // 38
	{@"MTLDataTypeShort3", 8}, // 39
	{@"MTLDataTypeShort4", 8}, // 40
	{@"MTLDataTypeUShort", 2}, // 41
	{@"MTLDataTypeUShort2", 4}, // 42
	{@"MTLDataTypeUShort3", 8}, // 43
	{@"MTLDataTypeUShort4", 8}, // 44
	{@"MTLDataTypeChar", 1}, // 45
	{@"MTLDataTypeChar2", 2}, // 46
	{@"MTLDataTypeChar3", 4}, // 47
	{@"MTLDataTypeChar4", 4}, // 48
	{@"MTLDataTypeUChar", 1}, // 49
	{@"MTLDataTypeUChar2", 2}, // 50
	{@"MTLDataTypeUChar3", 4}, // 51
	{@"MTLDataTypeUChar4", 4}, // 52
	{@"MTLDataTypeBool", 1}, // 53
	{@"MTLDataTypeBool2", 2}, // 54
	{@"MTLDataTypeBool3", 4}, // 55
	{@"MTLDataTypeBool4", 4}, // 56
	{nil, 0}, // 57
	{@"MTLDataTypeTexture", 8}, // 58
	{@"MTLDataTypeSampler", 8}, // 59
	{@"MTLDataTypePointer", 8}, // 60
	{nil, 0}, // 61
	{@"MTLDataTypeR8Unorm", 0}, // 62
	{@"MTLDataTypeR8Snorm", 0}, // 63
	{@"MTLDataTypeR16Unorm", 0}, // 64
	{@"MTLDataTypeR16Snorm", 0}, // 65
	{@"MTLDataTypeRG8Unorm", 0}, // 66
	{@"MTLDataTypeRG8Snorm", 0}, // 67
	{@"MTLDataTypeRG16Unorm", 0}, // 68
	{@"MTLDataTypeRG16Snorm", 0}, // 69
	{@"MTLDataTypeRGBA8Unorm", 0}, // 70
	{@"MTLDataTypeRGBA8Unorm_sRGB", 0}, // 71
	{@"MTLDataTypeRGBA8Snorm", 0}, // 72
	{@"MTLDataTypeRGBA16Unorm", 0}, // 73
	{@"MTLDataTypeRGBA16Snorm", 0}, // 74
	{@"MTLDataTypeRGB10A2Unorm", 0}, // 75
	{@"MTLDataTypeRG11B10Float", 0}, // 76
	{@"MTLDataTypeRGB9E5Float", 0}, // 77
	{@"MTLDataTypeRenderPipeline", 8}, // 78
	{@"MTLDataTypeComputePipeline", 8}, // 79
	{@"MTLDataTypeIndirectCommandBuffer", 8}, // 80
	{@"MTLDataTypeLong", 8}, // 81
	{@"MTLDataTypeLong2", 16}, // 82
	{@"MTLDataTypeLong3", 32}, // 83
	{@"MTLDataTypeLong4", 32}, // 84
	{@"MTLDataTypeULong", 8}, // 85
	{@"MTLDataTypeULong2", 16}, // 86
	{@"MTLDataTypeULong3", 32}, // 87
	{@"MTLDataTypeULong4", 32}, // 88
	{@"MTLDataTypeDouble", 0}, // 89
	{@"MTLDataTypeDouble2", 0}, // 90
	{@"MTLDataTypeDouble3", 0}, // 91
	{@"MTLDataTypeDouble4", 0}, // 92
	{@"MTLDataTypeFloat8", 0}, // 93
	{@"MTLDataTypeFloat16", 0}, // 94
	{@"MTLDataTypeHalf8", 0}, // 95
	{@"MTLDataTypeHalf16", 0}, // 96
	{@"MTLDataTypeInt8", 0}, // 97
	{@"MTLDataTypeInt16", 0}, // 98
	{@"MTLDataTypeUInt8", 0}, // 99
	{@"MTLDataTypeUInt16", 0}, // 100
	{@"MTLDataTypeShort8", 0}, // 101
	{@"MTLDataTypeShort16", 0}, // 102
	{@"MTLDataTypeUShort8", 0}, // 103
	{@"MTLDataTypeUShort16", 0}, // 104
	{@"MTLDataTypeChar8", 0}, // 105
	{@"MTLDataTypeChar16", 0}, // 106
	{@"MTLDataTypeUChar8", 0}, // 107
	{@"MTLDataTypeUChar16", 0}, // 108
	{@"MTLDataTypeLong8", 0}, // 109
	{@"MTLDataTypeLong16", 0}, // 110
	{@"MTLDataTypeULong8", 0}, // 111
	{@"MTLDataTypeULong16", 0}, // 112
	{@"MTLDataTypeDouble8", 0}, // 113
	{@"MTLDataTypeDouble16", 0}, // 114
	{@"MTLDataTypeVisibleFunctionTable", 8}, // 115
	{@"MTLDataTypeIntersectionFunctionTable", 8}, // 116
	{@"MTLDataTypePrimitiveAccelerationStructure", 8}, // 117
	{@"MTLDataTypeInstanceAccelerationStructure", 8}, // 118
	{@"MTLDataTypeBool8", 0}, // 119
	{@"MTLDataTypeBool16", 0}, // 120
	{@"MTLDataTypeBFloat", 2}, // 121
	{@"MTLDataTypeBFloat2", 4}, // 122
	{@"MTLDataTypeBFloat3", 8}, // 123
	{@"MTLDataTypeBFloat4", 8}, // 124
	{@"MTLDataTypeBFloat8", 0}, // 125
	{@"MTLDataTypeBFloat16", 0}, // 126
	{@"MTLDataTypeBFloat2x2", 4}, // 127
	{@"MTLDataTypeBFloat2x3", 8}, // 128
	{@"MTLDataTypeBFloat2x4", 8}, // 129
	{@"MTLDataTypeBFloat3x2", 4}, // 130
	{@"MTLDataTypeBFloat3x3", 8}, // 131
	{@"MTLDataTypeBFloat3x4", 8}, // 132
	{@"MTLDataTypeBFloat4x2", 4}, // 133
	{@"MTLDataTypeBFloat4x3", 8}, // 134
	{@"MTLDataTypeBFloat4x4", 8}, // 135
};

const NSUInteger kDataTypeCount = sizeof(kDataTypes) / sizeof(*kDataTypes);

}

NSString* MTLDataTypeString(NSUInteger dataType)
{
	if (dataType < kDataTypeCount && kDataTypes[dataType].name != nil) {
		return kDataTypes[dataType].name;
	}
	return @"Unknown";
}

NSUInteger MTLDataTypeGetAlignment(NSUInteger dataType)
{
	return dataType < kDataTypeCount ? kDataTypes[dataType].alignment : 0;
}
