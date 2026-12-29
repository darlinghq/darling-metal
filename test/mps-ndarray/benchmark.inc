// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

static void benchmark(const Fixture& fixture, const std::string& name, unsigned samples = 3) {
    Pass pass;
    bool arithmetic = false;
    float expected = 0;
    if (name == "f32") {
        Tensor a(fixture, f32, {1024, 1024}), b(fixture, f32, {1024, 1024}), out(fixture, f32, {1024, 1024});
        std::fill_n(static_cast<float*>(a.buffer->contents()), a.count, 1.0f);
        std::fill_n(static_cast<float*>(b.buffer->contents()), b.count, 2.0f);
        pass.bind(0, a);
        pass.bind(1, b);
        pass.bind(8, out);
        pass.settings.multiply = 1;
        pass.settings.alpha = 1;
        arithmetic = true;
        expected = 2048;
    } else if (name == "f16") {
        Tensor a(fixture, f16, {256, 256, 8}), b(fixture, f16, {256, 256, 8}), out(fixture, f16, {256, 256, 8});
        std::fill_n(static_cast<_Float16*>(a.buffer->contents()), a.count, _Float16(1));
        std::fill_n(static_cast<_Float16*>(b.buffer->contents()), b.count, _Float16(2));
        pass.bind(0, a);
        pass.bind(1, b);
        pass.bind(8, out);
        pass.settings.multiply = 1;
        pass.settings.alpha = 1;
        arithmetic = true;
        expected = 512;
    } else if (name == "quantized") {
        Tensor a(fixture, 4, {512, 512}), b(fixture, 8, {512, 512}), out(fixture, f32, {512, 512});
        Tensor table(fixture, f32, {16}), scale(fixture, f32, {512});
        std::memset(a.buffer->contents(), 0x11, a.count / 2);
        std::memset(b.buffer->contents(), 2, b.count);
        table.put(1, 3.0f);
        std::fill_n(static_cast<float*>(scale.buffer->contents()), scale.count, 0.5f);
        pass.bind(0, a);
        pass.bind(1, b);
        pass.bind(2, table);
        pass.bind(5, scale);
        pass.bind(8, out);
        pass.settings.multiply = 1;
        pass.settings.alpha = 1;
        pass.settings.scheme[0] = MPSNDArrayKernelLUT;
        pass.settings.scheme[1] = MPSNDArrayKernelAffine;
        arithmetic = true;
        expected = 1536;
    } else if (name == "gather" || name == "gradient") {
        Tensor data(fixture, f32, {64, 32768}), indices(fixture, i32, {65536});
        Tensor gathered(fixture, f32, {64, 65536});
        std::fill_n(static_cast<float*>(data.buffer->contents()), data.count, 2.0f);
        for (size_t i = 0; i < indices.count; ++i) {
            indices.put(i, int32_t(i % 32768));
        }
        pass.bind(0, data);
        pass.bind(1, indices);
        pass.settings.axis = 1;
        if (name == "gradient") {
            Tensor out(fixture, f32, {64, 32768});
            std::fill_n(static_cast<float*>(gathered.buffer->contents()), gathered.count, 2.0f);
            pass.bind(2, gathered);
            pass.bind(8, out);
            pass.settings.operation = MPSNDArrayKernelGatherGradient;
            expected = 4;
        } else {
            pass.bind(8, gathered);
            pass.settings.operation = MPSNDArrayKernelGather;
            expected = 2;
        }
    } else if (name == "slice") {
        Tensor source(fixture, f32, {4096, 2048}), out(fixture, f32, {2048, 2048});
        std::fill_n(static_cast<float*>(source.buffer->contents()), source.count, 3.0f);
        pass.bind(0, source);
        pass.bind(8, out);
        pass.settings.operation = MPSNDArrayKernelSlice;
        pass.settings.step[0] = 2;
        pass.settings.step[1] = 1;
        expected = 3;
    } else if (name == "addition") {
        Tensor a(fixture, f32, {2048, 2048}), b(fixture, f32, {1, 2048}), out(fixture, f32, {2048, 2048});
        std::fill_n(static_cast<float*>(a.buffer->contents()), a.count, 3.0f);
        for (size_t row = 0; row < b.count; ++row) {
            b.put(row, float(row % 7));
        }
        pass.bind(0, a);
        pass.bind(1, b);
        pass.bind(8, out);
        expected = 3 + (2047 % 7);
    } else {
        throw std::invalid_argument("unknown benchmark");
    }
    size_t resultIndex = pass.settings.count - 1;
    // Use the same pipeline and threadgroup size once before timing the full grid.
    fixture.run(pass.settings, pass.buffers, arithmetic, 1, name == "addition", true);
    for (unsigned attempt = 0; attempt < samples; ++attempt) {
        const double seconds = fixture.run(pass.settings, pass.buffers, arithmetic, 1, name == "addition");
        const float actual = name == "f16" ? float(static_cast<_Float16*>(pass.buffers[8]->contents())[resultIndex]) :
            static_cast<float*>(pass.buffers[8]->contents())[resultIndex];
        check(actual == expected, "benchmark result");
        std::cout << name << ' ' << seconds << std::endl;
    }
}
