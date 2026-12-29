// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#include <indium/indium.hpp>
#include "MPSCNNImageOperationTypes.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>
#include <cmath>
#include <chrono>
#include <numeric>
#include <limits>
#include <fstream>
#include <iostream>
#include <iterator>
#include <map>
#include <stdexcept>
#include <thread>
#include <vector>

using namespace Indium;

static void check(bool passed, const char* message) {
    if (!passed) {
        throw std::runtime_error(message);
    }
}

class DeviceEvents {
public:
    explicit DeviceEvents(std::shared_ptr<Device> device) : device(device), thread([this] {
        while (running) {
            this->device->pollEvents(UINT64_MAX);
        }
    }) {}
    ~DeviceEvents() {
        running = false;
        device->wakeupEventLoop();
        thread.join();
    }
private:
    std::shared_ptr<Device> device;
    std::atomic<bool> running{true};
    std::thread thread;
};

static std::shared_ptr<ComputePipelineState> load(const std::shared_ptr<Device>& device,
                                                    const std::string& directory, const std::string& name) {
    std::ifstream binary(directory + "/" + name + ".spv", std::ios::binary);
    std::ifstream bindings(directory + "/" + name + ".bindings");
    std::vector<char> spirv{std::istreambuf_iterator<char>(binary), std::istreambuf_iterator<char>()};
    check(!spirv.empty() && bindings.good(), "shader fixtures are missing");
    LibraryReflection reflection;
    auto& function = reflection.functions[name];
    function.functionType = FunctionType::Kernel;
    uint32_t offset, size, nullMask, srgbMask;
    check(bool(bindings >> offset >> size >> nullMask >> srgbMask), "texture flags are missing");
    if (size) {
        function.textureFlags = FunctionReflection::TextureFlags{offset, size, nullMask, srgbMask};
    }
    const std::map<std::string, TextureAccessType> accessModes{
        {"Read", TextureAccessType::Fetch}, {"Write", TextureAccessType::Write},
        {"ReadWrite", TextureAccessType::ReadWrite}, {"Sample", TextureAccessType::Sample},
        {"Fetch", TextureAccessType::Fetch},
    };
    std::string kind;
    while (bindings >> kind) {
        BindingDescriptor binding;
        std::string access;
        check(bool(bindings >> binding.index >> binding.internalIndex >> access), "invalid shader binding");
        binding.type = kind == "Texture" ? BindingType::Texture : BindingType::Buffer;
        binding.textureAccessType = accessModes.at(access);
        function.bindings.push_back(binding);
    }
    std::string error;
    auto library = device->newLibrary(spirv.data(), spirv.size(), reflection, &error);
    if (!library) {
        throw std::runtime_error(name + " could not load: " + error);
    }
    auto kernel = library->newFunction(name);
    check(kernel != nullptr, "function is missing");
    auto pipeline = device->newComputePipelineState(kernel);
    if (!pipeline) {
        throw std::runtime_error(name + " could not create pipeline: " + error);
    }
    return pipeline;
}

static void complete(const std::shared_ptr<CommandBuffer>& buffer) {
    buffer->commit();
    buffer->waitUntilCompleted();
}

struct Harness {
    std::shared_ptr<Device> device;
    std::shared_ptr<CommandQueue> queue;
    std::string directory;
    std::map<std::string, std::shared_ptr<ComputePipelineState>> pipelines;

    template<class P>
    double dispatch(const std::string& entry, const P& p, Size grid,
                  const std::vector<std::shared_ptr<Texture>>& textures,
                  const std::vector<std::shared_ptr<Buffer>>& buffers = {}) {
        auto& pipeline = pipelines[entry];
        if (!pipeline) pipeline = load(device, directory, entry);
        auto start = std::chrono::steady_clock::now();
        auto cb = queue->commandBuffer();
        auto encoder = cb->computeCommandEncoder();
        encoder->setComputePipelineState(pipeline);
        encoder->setBytes(&p, sizeof(p), 0);
        for (size_t i = 0; i < textures.size(); ++i) encoder->setTexture(textures[i], i);
        for (size_t i = 0; i < buffers.size(); ++i) encoder->setBuffer(buffers[i], 0, i + 1);
        encoder->dispatchThreadgroups({(grid.width + 3) / 4, grid.height, grid.depth}, {4, 1, 1});
        encoder->endEncoding();
        complete(cb);
        return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
    }

    template<class T>
    std::shared_ptr<Buffer> buffer(const std::vector<T>& values) {
        size_t bytes = values.size() * sizeof(T);
        auto result = device->newBuffer(bytes, ResourceOptions::StorageModeShared);
        std::copy(values.begin(), values.end(), static_cast<T*>(result->contents()));
        return result;
    }
};

static constexpr float sentinel = -113.0f;

struct Image {
    uint32_t width, height, channels, count, slices, components;
    bool half;
    std::shared_ptr<Texture> storage, view;
    std::vector<float> data;

    Image(Harness& harness, uint32_t width, uint32_t height, uint32_t channels, uint32_t count,
          bool half = false, bool use2DView = false)
        : width(width), height(height), channels(channels), count(count), slices((channels + 3) / 4),
          components(channels < 3 ? channels : 4), half(half), data(width * height * channels * count, sentinel) {
        constexpr PixelFormat formats[2][4] = {
            {PixelFormat::R32Float, PixelFormat::RG32Float, PixelFormat::Invalid, PixelFormat::RGBA32Float},
            {PixelFormat::R16Float, PixelFormat::RG16Float, PixelFormat::Invalid, PixelFormat::RGBA16Float},
        };
        auto descriptor = TextureDescriptor::texture2DDescriptor(formats[half][components - 1], width, height, false);
        descriptor.textureType = use2DView ? TextureType::e2D : TextureType::e2DArray;
        descriptor.arrayLength = count * slices;
        descriptor.usage = TextureUsage::ShaderRead | TextureUsage::ShaderWrite;
        storage = harness.device->newTexture(descriptor);
        check(storage != nullptr, "image texture allocation failed");
        view = use2DView ? storage->newTextureView(descriptor.pixelFormat, TextureType::e2DArray, {0, 1}, {0, 1}) : storage;
        check(view != nullptr, "2D array view failed");
    }

    float& at(uint32_t x, uint32_t y, uint32_t c, uint32_t image = 0) {
        return data[((image * height + y) * width + x) * channels + c];
    }

    float get(int x, int y, uint32_t c, uint32_t image = 0) const {
        if (x < 0 || y < 0 || x >= int(width) || y >= int(height)) return 0;
        return data[((image * height + y) * width + x) * channels + c];
    }

    void pattern(int seed) {
        for (size_t i = 0; i < data.size(); ++i) data[i] = float((i * 3 + seed) % 29) / 8 - 1.75f;
    }

    template<class T>
    void transfer(bool upload) {
        std::vector<T> texels(width * height * components);
        const auto region = Region::make2D(0, 0, width, height);
        const size_t row = width * components * sizeof(T);
        for (uint32_t image = 0; image < count; ++image) {
            for (uint32_t plane = 0; plane < slices; ++plane) {
                uint32_t layer = image * slices + plane;
                if (!upload) storage->getBytes(region, 0, layer, texels.data(), row, row * height);
                for (uint32_t y = 0; y < height; ++y) {
                    for (uint32_t x = 0; x < width; ++x) {
                        for (uint32_t lane = 0; lane < components; ++lane) {
                            uint32_t c = plane * 4 + lane;
                            T& packed = texels[(y * width + x) * components + lane];
                            if (upload) packed = c < channels ? T(at(x, y, c, image)) : T(sentinel);
                            else if (c < channels) at(x, y, c, image) = float(packed);
                        }
                    }
                }
                if (upload) storage->replaceRegion(region, 0, layer, texels.data(), row, row * height);
            }
        }
    }

    void upload() { if (half) transfer<_Float16>(true); else transfer<float>(true); }

    void verify(const std::vector<float>& expected, const char* message, float tolerance = 0.00006f) {
        if (half) transfer<_Float16>(false); else transfer<float>(false);
        for (size_t i = 0; i < data.size(); ++i) {
            float reference = half ? float(_Float16(expected[i])) : expected[i];
            if (std::abs(reference - data[i]) <= tolerance * std::max(1.0f, std::abs(reference))) continue;
            throw std::runtime_error(std::string(message) + " at " + std::to_string(i) +
                ": got " + std::to_string(data[i]) + ", expected " + std::to_string(reference));
        }
    }

    CNNImageInfo source() const { return {width, height, channels, 0, 0, 0, slices, 0, 0, 0, 1, 1, 1, 1, 1, 1}; }
    CNNOutputInfo destination() const { return {0, 0, 0, width, height, count, channels, 0, 0, slices, half, channels}; }
};

static Size grid(CNNOutputInfo out) {
    return {out.width, out.height, out.count * ((out.channelStart % 4 + out.channels + 3) / 4)};
}

template<class Formula>
static std::vector<float> reference(Image& image, CNNOutputInfo out, const Formula& formula) {
    std::vector<float> result(image.data.size(), sentinel);
    std::swap(image.data, result);
    for (uint32_t n = 0; n < out.count; ++n) {
        for (uint32_t y = 0; y < out.height; ++y) {
            for (uint32_t x = 0; x < out.width; ++x) {
                for (uint32_t c = 0; c < out.channels; ++c) {
                    image.at(x + out.x, y + out.y, c + out.channelStart, n + out.image) = formula(x, y, c, n);
                }
            }
        }
    }
    std::swap(image.data, result);
    return result;
}

static void testSoftMax(Harness& h) {
    for (uint32_t channels : {1u, 2u, 3u, 4u, 9u}) {
        for (bool half : {false, true}) {
            Image src(h, 5, 3, channels, 2, half), dst(h, 7, 5, channels, 2, half), grad(h, 5, 3, channels, 2, half);
            src.pattern(15);
            for (float& x : src.data) x += 16;
            src.upload();
            grad.pattern(7);
            grad.upload();
            for (uint32_t log : {0u, 1u}) {
                std::fill(dst.data.begin(), dst.data.end(), sentinel);
                dst.upload();
                CNNSoftMaxPass p{src.source(), {}, dst.destination(), log};
                p.dst.x = p.dst.y = p.dst.image = 1;
                p.dst.width = 3;
                p.dst.height = 2;
                p.dst.count = 1;
                p.src.x = 0;
                p.src.y = 0;
                p.src.imageStart = 1;
                h.dispatch("cnnSoftMax", p, {3, 2, 1}, {src.view, dst.view});
                dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t) {
                    double total = 0;
                    for (uint32_t k = 0; k < channels; ++k) total += std::exp(double(src.get(x, y, k, 1)));
                    double normalized = std::exp(double(src.get(x, y, c, 1))) / total;
                    return log ? std::log(normalized) : normalized;
                }), "softmax");
                Image dx(h, 7, 5, channels, 2, half);
                dx.upload();
                p.src = grad.source();
                p.src.x = p.src.y = 0;
                p.src.imageStart = 1;
                p.other = dst.source();
                p.other.imageStart = 1;
                p.other.x = p.other.y = 1;
                h.dispatch("cnnSoftMaxGradient", p, {3, 2, 1}, {grad.view, dst.view, dx.view});
                dx.verify(reference(dx, p.dst, [&](int x, int y, uint32_t c, uint32_t) {
                    double sum = 0;
                    for (uint32_t k = 0; k < channels; ++k)
                        sum += grad.get(x, y, k, 1) * (log ? 1.0 : dst.get(x + 1, y + 1, k, 1));
                    double s = dst.get(x + 1, y + 1, c, 1);
                    double g = grad.get(x, y, c, 1);
                    return log ? g - std::exp(s) * sum : s * (g - sum);
                }), "softmax gradient", half ? 0.001f : 0.00006f);
            }
        }
    }
}

static void testReduce(Harness& h, bool half) {
    Image src(h, 7, 5, 9, 2, half);
    src.pattern(3);
    src.upload();
    for (uint32_t axis = 0; axis < 3; ++axis) {
        Image dst(h, 7, 5, axis == 2 ? 3 : 9, 2, half);
        CNNReducePass p{src.source(), {}, dst.destination()};
        p.src.channelStart = 4;
        p.src.channels = 5;
        p.dst.channels = axis == 2 ? 1 : 5;
        p.dst.channelStart = axis == 2 ? 0 : 4;
        p.dst.x = p.dst.y = 1;
        p.dst.width = axis == 0 ? 1 : 3;
        p.dst.height = axis == 1 ? 1 : 3;
        p.axis = axis;
        p.srcX = 2;
        p.srcY = 1;
        p.width = p.height = 3;
        for (uint32_t op = 0; op < (axis == 2 ? 6u : 4u); ++op) {
            std::fill(dst.data.begin(), dst.data.end(), sentinel);
            dst.upload();
            p.operation = op;
            p.weight = op == 0 && axis == 2 ? 0.75f : 1.0f;
            h.dispatch("cnnReduce", p, grid(p.dst), {src.view, dst.view});
            dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                std::vector<double> values;
                if (axis == 0) for (int i = 2; i < 5; ++i) values.push_back(src.get(i, y + 1, c + 4, n));
                if (axis == 1) for (int i = 1; i < 4; ++i) values.push_back(src.get(x + 2, i, c + 4, n));
                if (axis == 2) for (int i = 4; i < 9; ++i) values.push_back(src.get(x + 2, y + 1, i, n));
                auto low = std::min_element(values.begin(), values.end());
                auto high = std::max_element(values.begin(), values.end());
                double total = std::accumulate(values.begin(), values.end(), 0.0);
                if (op == 0) return total * p.weight;
                if (op == 1) return total / values.size();
                if (op == 2) return *low;
                if (op == 3) return *high;
                return double((op == 4 ? low : high) - values.begin());
            }), "unary reduction");
        }
    }
    Image weights(h, 7, 5, 9, 2, half);
    weights.pattern(7);
    for (size_t i = 0; i < weights.data.size(); i += 3) weights.data[i] = 0;
    weights.upload();
    for (uint32_t op = 0; op < 4; ++op) {
        Image dst(h, 5, 3, op == 3 ? 15 : 1, 2, half);
        dst.upload();
        CNNReducePass p{src.source(), weights.source(), dst.destination()};
        p.operation = op;
        p.width = p.otherWidth = 5;
        p.height = p.otherHeight = 3;
        p.srcX = 1;
        p.windowX = 2;
        p.windowY = 1;
        p.strideX = 2;
        p.strideY = 1;
        h.dispatch("cnnReduceBinary", p, grid(p.dst), {src.view, weights.view, dst.view});
        dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
            int dx = op == 3 ? (int(c % 5) - 2) * 2 : 0;
            int dy = op == 3 ? int(c / 5) - 1 : 0;
            double dot = 0;
            int nonzeros = 0;
            for (uint32_t k = 0; k < src.channels; ++k) {
                float w = weights.get(x + dx, y + dy, k, n);
                dot += src.get(x + 1, y, k, n) * w;
                nonzeros += w != 0;
            }
            if (op == 1) return dot / src.channels;
            if (op == 2) return nonzeros ? dot / nonzeros : 0;
            return dot;
        }), "weighted reduction or local correlation");
    }
}

static void testArithmetic(Harness& h, bool half) {
    Image a(h, 5, 3, 7, 2, half), b(h, 1, 3, 1, 2, half), out(h, 5, 3, 7, 2, half);
    a.pattern(4);
    b.pattern(11);
    for (float& x : b.data) if (x == 0) x = 0.25f;
    a.upload();
    b.upload();
    auto mask = h.buffer(std::vector<uint32_t>(out.data.size(), 0));
    CNNArithmeticPass p{a.source(), b.source(), out.destination()};
    p.other.strideX = p.otherStride = 0;
    p.srcStride = 1;
    p.primaryScale = 1.5f;
    p.secondaryScale = -0.5f;
    p.bias = 0.5f;
    p.minimum = -1;
    p.maximum = 2;
    p.threshold = 0.25f;
    p.hasMask = 1;
    p.maskWidth = out.width;
    p.maskHeight = out.height;
    p.maskChannels = out.channels;
    p.dst.x = 1;
    p.dst.width = 4;
    p.src.x = 1;
    for (uint32_t operation = 0; operation <= 4; ++operation) {
        p.operation = operation;
        for (uint32_t comparison = 0; comparison < (operation == 4 ? 6u : 1u); ++comparison) {
            std::fill(out.data.begin(), out.data.end(), sentinel);
            out.upload();
            p.compare = comparison;
            h.dispatch("cnnArithmetic", p, grid(p.dst), {a.view, b.view, out.view}, {mask});
            out.verify(reference(out, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                double primary = a.get(x + 1, y, c, n);
                double secondary = b.get(0, y, 0, n);
                if (operation == 4) {
                    bool eq = std::abs(primary - secondary) <= 0.25;
                    const bool tests[] = {eq, !eq, primary < secondary, primary <= secondary, primary > secondary, primary >= secondary};
                    return tests[comparison] ? 1.0 : 0.0;
                }
                primary *= 1.5;
                secondary *= -0.5;
                double result[] = {primary + secondary, primary - secondary, primary * secondary, primary / secondary};
                return std::clamp(result[operation] + 0.5, -1.0, 2.0);
            }), "arithmetic");
        }
    }
    p.operation = 2;
    p.dst.image = 1;
    p.dst.count = 1;
    p.src.imageStart = p.other.imageStart = 1;
    h.dispatch("cnnArithmetic", p, grid(p.dst), {a.view, b.view, out.view}, {mask});
    const auto* flags = static_cast<const uint32_t*>(mask->contents());
    for (uint32_t n = 1; n < out.count; ++n)
        for (uint32_t y = 0; y < out.height; ++y)
            for (uint32_t x = 1; x < out.width; ++x)
                for (uint32_t c = 0; c < out.channels; ++c) {
                    double v = -0.75 * a.get(x, y, c, n) * b.get(0, y, 0, n) + 0.5;
                    check(flags[((n * out.height + y) * out.width + x) * out.channels + c] == (v >= -1 && v <= 2),
                        "arithmetic clamp derivative");
                }
    Image incoming(h, 5, 3, 7, 2, half), db(h, 1, 3, 1, 2, half);
    incoming.pattern(8);
    incoming.upload();
    for (uint32_t op = 0; op <= 2; ++op) {
        db.upload();
        CNNArithmeticPass q = p;
        q.operation = op;
        q.src = incoming.source();
        q.src.imageStart = 1;
        q.other = a.source();
        q.other.imageStart = 1;
        q.maskFirstImage = 1;
        q.maskImageCount = 1;
        q.targetFirstImage = 1;
        q.otherStride = 1;
        q.dst = db.destination();
        q.targetWidth = incoming.width;
        q.targetHeight = incoming.height;
        q.targetChannels = incoming.channels;
        q.targetStrideY = 1;
        q.secondary = 1;
        q.primaryScale = op == 1 ? -1.0f : 1.0f;
        q.clipX = 1;
        q.other.x = 1;
        q.clipWidth = 4;
        q.clipHeight = 3;
        h.dispatch("cnnArithmeticGradient", q, grid(q.dst), {incoming.view, a.view, db.view}, {mask});
        db.verify(reference(db, q.dst, [&](int, int y, uint32_t, uint32_t n) {
            if (n == 0) return 0.0;
            double sum = 0;
            for (uint32_t x = 1; x < 5; ++x)
                for (uint32_t c = 0; c < incoming.channels; ++c) {
                    double v = -0.75 * a.get(x, y, c, n) * b.get(0, y, 0, n) + 0.5;
                    if (v >= -1 && v <= 2) sum += incoming.get(x, y, c, n) * (op == 2 ? -0.5 * a.get(x, y, c, n) : op == 1 ? -1 : 1);
                }
            return sum;
        }), "arithmetic broadcast gradient", half ? 0.001f : 0.00006f);
    }
}

static void testDropout(Harness& h, bool half) {
    Image src(h, 17, 7, 5, 2, half), dst(h, 19, 9, 5, 2, half);
    src.pattern(3);
    src.upload();
    dst.upload();
    auto mask = h.buffer(std::vector<float>(dst.data.size(), 0));
    CNNDropoutPass p{src.source(), dst.destination()};
    p.dst.x = p.dst.y = 1;
    p.dst.width = 17;
    p.dst.height = 7;
    p.src.x = p.src.y = 0;
    p.strideX = 1;
    p.strideY = 1;
    p.seed = 1234567;
    p.sequence = 4;
    p.probability = 0.5f;
    p.width = dst.width;
    p.height = dst.height;
    p.channels = dst.channels;
    p.writeMask = 1;
    h.dispatch("cnnDropout", p, grid(p.dst), {src.view, dst.view}, {mask});
    const auto* bits = static_cast<const float*>(mask->contents());
    auto kept = [&](int x, int y, uint32_t c, uint32_t n) {
        return bits[((n * dst.channels + c) * dst.height + y) * dst.width + x];
    };
    float rate = std::accumulate(bits, bits + dst.data.size(), 0.0f) / (17 * 7 * 5 * 2);
    check(rate > 0.3f && rate < 0.7f, "dropout keep rate");
    dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
        float bit = kept(x + 1, y + 1, c, n);
        check((bit == 1 || bit == 0) && bit == kept(x + 1, y + 1, 0, n), "dropout broadcast mask");
        return bit * src.get(x, y, c, n) / p.probability;
    }), "dropout");
    Image dx(h, 17, 7, 5, 2, half);
    dx.upload();
    p.dst = dx.destination();
    p.src = src.source();
    p.maskX = p.maskY = 1;
    p.clipX = p.clipY = 1;
    p.clipWidth = 17;
    p.clipHeight = 7;
    p.clipCount = p.gradientCount = src.count;
    h.dispatch("cnnDropoutGradient", p, grid(p.dst), {src.view, dx.view}, {mask});
    dx.verify(reference(dx, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
        return kept(x + 1, y + 1, c, n) * src.get(x, y, c, n) / p.probability;
    }), "dropout gradient");
}
static int edge(int k, int length, uint32_t mode) {
    if (k >= 0 && k < length) return k;
    if (mode == 0 || mode == 4) return -1;
    if (mode == 1) return std::clamp(k, 0, length - 1);
    if (length == 1) return 0;
    int period = mode == 2 ? 2 * length - 2 : 2 * length;
    while (k < 0) k += period;
    k %= period;
    return k < length ? k : period - k - (mode == 3);
}

static double bilinear(const Image& src, double x, double y, uint32_t c, uint32_t n, uint32_t mode) {
    double sum = 0;
    auto loX = int(std::floor(x)), loY = int(std::floor(y));
    for (int j = loY; j <= loY + 1; ++j)
        for (int i = loX; i <= loX + 1; ++i)
            sum += src.get(edge(i, src.width, mode), edge(j, src.height, mode), c, n) *
                   (1 - std::abs(x - i)) * (1 - std::abs(y - j));
    return sum;
}

static void testGeometry(Harness& h, bool half) {
    Image src(h, 5, 3, 6, 2, half);
    src.pattern(6);
    src.upload();
    auto dummy = h.buffer(std::vector<float>{0});
    {
        Image dst(h, 7, 5, 8, 2, half);
        dst.upload();
        CNNGeometryPass p{src.source(), {}, dst.destination()};
        p.dst.x = 2;
        p.dst.y = p.dst.image = 1;
        p.dst.width = 3;
        p.dst.height = 2;
        p.dst.channels = 2;
        p.dst.channelStart = 4;
        p.dst.count = 1;
        p.src.x = 1;
        p.src.y = -1;
        p.src.imageStart = 1;
        p.src.channelStart = 4;
        p.src.channels = 2;
        h.dispatch("cnnGeometry", p, grid(p.dst), {src.view, dst.view}, {dummy});
        dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t) {
            return src.get(x + 1, y - 1, c + 4, 1);
        }), "slice");
    }
    {
        Image dst(h, 3, 2, 15, 2, half), restored(h, 5, 3, 6, 2, half);
        dst.upload();
        restored.upload();
        CNNGeometryPass p{src.source(), {}, dst.destination()};
        p.operation = 1;
        p.width = dst.width;
        p.height = dst.height;
        h.dispatch("cnnGeometry", p, grid(p.dst), {src.view, dst.view}, {dummy});
        dst.verify(src.data, "reshape");
        CNNGeometryPass q{dst.source(), src.source(), restored.destination()};
        q.width = q.clipWidth = dst.width;
        q.height = q.clipHeight = dst.height;
        q.regions = src.count;
        h.dispatch("cnnReshapeGradient", q, grid(q.dst), {dst.view, restored.view});
        restored.verify(src.data, "reshape gradient");
    }
    {
        Image dst(h, 7, 5, 6, 2, half);
        CNNGeometryPass p{src.source(), {}, dst.destination()};
        p.src.edge = 1;
        p.operation = 3;
        p.width = dst.width;
        p.height = dst.height;
        for (uint32_t corners : {0u, 1u}) {
            dst.upload();
            p.corners = corners;
            h.dispatch("cnnGeometry", p, grid(p.dst), {src.view, dst.view}, {dummy});
            dst.verify(reference(dst, p.dst, [&](double x, double y, uint32_t c, uint32_t n) {
                double sx = corners ? x * 4 / 6 : (x + 0.5) * 5 / 7 - 0.5;
                double sy = corners ? y * 2 / 4 : (y + 0.5) * 3 / 5 - 0.5;
                return bilinear(src, sx, sy, c, n, 1);
            }), "bilinear resize", half ? 0.001f : 0.00006f);
        }
    }
    {
        const std::vector<float> boxes{0.25f, 0.25f, 0.5f, 0.75f, -0.5f, 0.0f, 1.0f, 1.0f};
        auto regions = h.buffer(boxes);
        Image dst(h, 3, 5, 6, 4, half);
        dst.upload();
        CNNGeometryPass p{src.source(), {}, dst.destination()};
        p.src.edge = 1;
        p.operation = 4;
        p.width = dst.width;
        p.height = dst.height;
        p.regions = 2;
        h.dispatch("cnnGeometry", p, grid(p.dst), {src.view, dst.view}, {regions});
        dst.verify(reference(dst, p.dst, [&](double x, double y, uint32_t c, uint32_t n) {
            uint32_t box = n % 2 * 4;
            double u = boxes[box] + x / 2 * boxes[box + 2], v = boxes[box + 1] + y / 4 * boxes[box + 3];
            if (u < 0 || u > 1 || v < 0 || v > 1) return 0.0;
            return bilinear(src, u * 4, v * 2, c, n / 2, 1);
        }), "crop and resize", half ? 0.001f : 0.00006f);
    }
    {
        Image coords(h, 7, 3, 2, 2, half), dst(h, 7, 3, 6, 2, half);
        coords.pattern(10);
        coords.upload();
        CNNGeometryPass p{src.source(), coords.source(), dst.destination()};
        p.dst.x = 1;
        p.dst.width = 6;
        p.other.x = 0;
        for (uint32_t absolute : {0u, 1u}) {
            std::fill(dst.data.begin(), dst.data.end(), sentinel);
            dst.upload();
            p.corners = absolute;
            p.src.edge = absolute;
            h.dispatch("cnnGridSample", p, grid(p.dst), {src.view, coords.view, dst.view});
            dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                double u = coords.get(x, y, 0, n), v = coords.get(x, y, 1, n);
                return bilinear(src, u + (absolute ? 0 : x), v + (absolute ? 0 : y), c, n, absolute);
            }), "grid sample", half ? 0.001f : 0.00006f);
        }
    }
    {
        Image dst(h, 8, 5, 11, 2, half), incoming(h, 8, 5, 11, 2, half), dx(h, 5, 3, 6, 2, half);
        incoming.pattern(8);
        incoming.upload();
        auto fill = h.buffer(std::vector<float>(11, 1.25f));
        CNNGeometryPass p{src.source(), {}, dst.destination()};
        p.src.x = -2;
        p.src.y = -1;
        p.before = 2;
        p.operation = 2;
        p.regions = 1;
        for (uint32_t mode = 0; mode <= 4; ++mode) {
            dst.upload();
            dx.upload();
            p.src.edge = mode;
            h.dispatch("cnnGeometry", p, grid(p.dst), {src.view, dst.view}, {fill});
            auto input = [&](int x, int y, int c) {
                return std::array<int, 3>{edge(x - 2, 5, mode), edge(y - 1, 3, mode), edge(c - 2, 6, mode)};
            };
            dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                auto k = input(x, y, int(c));
                return *std::min_element(k.begin(), k.end()) < 0 ? (mode == 4 ? 1.25f : 0.0f) :
                    src.get(k[0], k[1], k[2], n);
            }), "padding");
            CNNGeometryPass q{incoming.source(), p.src, dx.destination()};
            q.before = p.before;
            q.shiftX = p.src.x;
            q.shiftY = p.src.y;
            q.clipWidth = 8;
            q.clipHeight = 5;
            q.channelCount = 11;
            q.regions = src.count;
            h.dispatch("cnnPadGradient", q, grid(q.dst), {incoming.view, dx.view});
            dx.verify(reference(dx, q.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                double sum = 0;
                for (int j = 0; j < 5; ++j)
                    for (int i = 0; i < 8; ++i)
                        for (int f = 0; f < 11; ++f)
                            if (input(i, j, f) == std::array<int, 3>{x, y, int(c)}) sum += incoming.get(i, j, f, n);
                return sum;
            }), "padding gradient");
        }
    }
}

static double localReference(const Image& image, const CNNLocalPass& p, int x, int y, int c, uint32_t n) {
    auto read = [&](int i, int j, int k) {
        i = edge(i, image.width, p.src.edge);
        j = edge(j, image.height, p.src.edge);
        return (i < 0 || j < 0 || k < 0 || k >= int(image.channels)) ? 0.0 : double(image.get(i, j, k, n));
    };
    double mean = 0, second = 0;
    auto update = [&](double v) { mean += v; second += v * v; };
    if (p.operation == 0) {
        for (int k = c - int(p.kw / 2); k < c - int(p.kw / 2) + int(p.kw); ++k) update(read(x, y, k));
    } else {
        for (int j = y - int(p.kh / 2); j < y - int(p.kh / 2) + int(p.kh); ++j)
            for (int i = x - int(p.kw / 2); i < x - int(p.kw / 2) + int(p.kw); ++i) update(read(i, j, c));
    }
    mean /= p.kw * p.kh;
    second /= p.kw * p.kh;
    bool contrast = p.operation == 2;
    double denominator = std::pow(p.config.delta + p.config.alpha * (contrast ? second - mean * mean : second), p.config.beta);
    double v = read(x, y, c);
    return contrast ? p.config.pm + p.config.ps * (v - p.config.p0 * mean) / denominator : v / denominator;
}

static void testLocal(Harness& h, bool half) {
    Image src(h, 5, 3, 5, 2, half), dst(h, 5, 3, 5, 2, half), incoming(h, 5, 3, 5, 2, half), dx(h, 5, 3, 5, 2, half);
    src.pattern(6);
    incoming.pattern(14);
    src.upload();
    incoming.upload();
    auto terms = h.buffer(std::vector<float>(src.data.size() * 4));
    for (uint32_t mode : {0u, 1u}) {
        for (uint32_t operation = 0; operation < 3; ++operation) {
            dst.upload();
            dx.upload();
            CNNLocalPass p{src.source(), incoming.source(), dst.destination(), {0.25f, 1.5f, 0.75f, 1.125f, -0.25f, 1.25f}};
            p.operation = operation;
            p.kw = operation == 0 ? 4 : 3;
            p.kh = operation == 0 ? 1 : 3;
            p.src.edge = mode;
            p.src.x = -1;
            p.width = src.width;
            p.height = src.height;
            p.count = src.count;
            h.dispatch("cnnLocalNormalize", p, grid(p.dst), {src.view, dst.view});
            dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                return localReference(src, p, x - 1, y, c, n);
            }), "local normalization", half ? 0.001f : 0.00006f);
            h.dispatch("cnnLocalNormalizeTerms", p, {p.width, p.height, p.count * src.channels},
                {src.view, incoming.view}, {terms});
            h.dispatch("cnnLocalNormalizeGradient", p, grid(p.dst), {src.view, dx.view}, {terms});
            auto loss = [&](uint32_t n) {
                double result = 0;
                for (uint32_t j = 0; j < src.height; ++j)
                    for (uint32_t i = 0; i < src.width; ++i)
                        for (uint32_t k = 0; k < src.channels; ++k)
                            result += localReference(src, p, int(i) - 1, j, k, n) * incoming.get(i, j, k, n);
                return result;
            };
            dx.verify(reference(dx, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                float& sample = src.at(x, y, c, n);
                float saved = sample;
                sample = saved + 0.0005f;
                double high = loss(n);
                float upper = sample;
                sample = saved - 0.0005f;
                double low = loss(n);
                float lower = sample;
                sample = saved;
                return (high - low) / (upper - lower);
            }), "local normalization gradient", half ? 0.001f : 0.0001f);
        }
    }
}
static void verifyBuffer(const std::shared_ptr<Buffer>& buffer, const std::vector<double>& expected, const char* message) {
    const auto* values = static_cast<const float*>(buffer->contents());
    for (size_t i = 0; i < expected.size(); ++i)
        if (std::abs(values[i] - expected[i]) > 0.0005 * std::max(1.0, std::abs(expected[i])) || !std::isfinite(values[i]))
            throw std::runtime_error(std::string(message) + " at " + std::to_string(i) + ": got " +
                std::to_string(values[i]) + ", expected " + std::to_string(expected[i]));
}

static double testNormalization(Harness& h, bool half, bool batch, uint32_t groups, uint32_t size = 0) {
    uint32_t channels = size ? 32 : 6, count = size ? 1 : 2;
    uint32_t width = size ? size : 13, height = size ? size : 11;
    Image src(h, width, height, channels, count, half), dst(h, width, height, channels, count, half);
    Image incoming(h, width, height, channels, count, half), dx(h, width, height, channels, count, half);
    src.pattern(13);
    incoming.pattern(17);
    src.upload();
    incoming.upload();
    dst.upload();
    dx.upload();

    CNNNormPass p{src.source(), incoming.source(), dst.destination()};
    p.groups = groups;
    p.batch = batch;
    p.images = src.count;
    p.width = src.width;
    p.height = src.height;
    p.tiles = (p.width * p.height + CNNNormTilePixels - 1) / CNNNormTilePixels;
    p.epsilon = 0.125f;
    p.statisticsGradient = 1;
    p.clipWidth = p.width;
    p.clipHeight = p.height;
    if (batch) p.activation = {2, 1.5f, -0.25f, 0};
    uint32_t slices = batch ? 1 : src.count;
    uint32_t elements = groups * slices;
    uint32_t channelsPerGroup = channels / groups;
    std::vector<float> gamma(channels), beta(channels);
    for (uint32_t c = 0; c < channels; ++c) {
        gamma[c] = 0.25f * (c % 5 + 2);
        beta[c] = -0.125f * (c % 5);
    }
    auto mean = h.buffer(std::vector<float>(elements, sentinel)), variance = h.buffer(std::vector<float>(elements, sentinel));
    auto samples = h.buffer(std::vector<float>(elements, sentinel));
    auto gb = h.buffer(gamma), bb = h.buffer(beta), slopes = h.buffer(std::vector<float>{0});
    auto tiles = h.buffer(std::vector<float>(p.tiles * src.channels * src.count * 4));
    auto dGamma = h.buffer(std::vector<float>(channels * slices, sentinel));
    auto dBeta = h.buffer(std::vector<float>(channels * slices, sentinel));
    auto dGroupGamma = batch ? dGamma : h.buffer(std::vector<float>(elements, sentinel));
    auto dGroupBeta = batch ? dBeta : h.buffer(std::vector<float>(elements, sentinel));

    double elapsed = 0;
    if (batch && src.count > 1) {
        for (uint32_t n = 0; n < src.count; ++n) {
            CNNNormPass image = p;
            image.images = 1;
            image.src.imageStart = n;
            image.accumulate = n > 0;
            elapsed += h.dispatch("cnnNormStatsTiles", image, {p.tiles, channels, 1}, {src.view}, {tiles});
            elapsed += h.dispatch("cnnNormStats", image, {groups, 1, 1}, {}, {tiles, mean, variance, samples});
        }
    } else {
        elapsed += h.dispatch("cnnNormStatsTiles", p, {p.tiles, channels, src.count}, {src.view}, {tiles});
        elapsed += h.dispatch("cnnNormStats", p, {groups, 1, slices}, {}, {tiles, mean, variance, samples});
    }
    elapsed += h.dispatch("cnnNormForward", p, grid(p.dst), {src.view, dst.view}, {gb, bb, mean, variance, slopes});
    elapsed += h.dispatch("cnnNormGradientTiles", p, {p.tiles, channels, src.count}, {src.view, incoming.view},
        {gb, bb, mean, variance, slopes, tiles});
    elapsed += h.dispatch("cnnNormGradientSums", p, {channels, 1, slices}, {}, {tiles, dGamma, dBeta});
    if (!batch) {
        elapsed += h.dispatch("cnnNormGroupGradientSums", p, {groups, 1, slices}, {}, {gb, dGamma, dBeta, dGroupGamma, dGroupBeta});
    }
    elapsed += h.dispatch("cnnNormGradient", p, grid(p.dst), {src.view, incoming.view, dx.view},
        {gb, bb, mean, variance, slopes, dGroupGamma, dGroupBeta, samples});
    if (size) return elapsed;

    size_t population = p.width * p.height * channelsPerGroup * (batch ? src.count : 1);
    std::vector<double> means(elements, 0), variances(elements, 0), dG(channels * slices, 0), dB(channels * slices, 0);
    std::vector<double> correctionX(elements, 0), correctionG(elements, 0);
    auto group = [&](uint32_t c, uint32_t n) { return (batch ? 0 : n * groups) + c / channelsPerGroup; };
    auto visit = [&](const auto& operation) {
        for (uint32_t n = 0; n < src.count; ++n)
            for (uint32_t y = 0; y < src.height; ++y)
                for (uint32_t x = 0; x < src.width; ++x)
                    for (uint32_t c = 0; c < src.channels; ++c)
                        operation(x, y, c, n, group(c, n));
    };
    visit([&](uint32_t x, uint32_t y, uint32_t c, uint32_t n, uint32_t i) { means[i] += src.get(x, y, c, n) / double(population); });
    visit([&](uint32_t x, uint32_t y, uint32_t c, uint32_t n, uint32_t i) {
        variances[i] += std::pow(src.get(x, y, c, n) - means[i], 2) / population;
    });
    verifyBuffer(mean, means, "normalization mean");
    verifyBuffer(variance, variances, "normalization variance");
    verifyBuffer(samples, std::vector<double>(elements, double(population)), "normalization sample count");
    auto normalized = [&](int x, int y, uint32_t c, uint32_t n) {
        uint32_t k = group(c, n);
        return (src.get(x, y, c, n) - means[k]) / std::sqrt(variances[k] + p.epsilon);
    };
    dst.verify(reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
        double u = normalized(x, y, c, n) * gamma[c] + beta[c];
        return batch ? u * 1.5 - 0.25 : u;
    }), "population normalization", half ? 0.001f : 0.00006f);
    visit([&](uint32_t x, uint32_t y, uint32_t c, uint32_t n, uint32_t i) {
        double g = incoming.get(x, y, c, n) * (batch ? 1.5 : 1.0);
        double xh = normalized(x, y, c, n);
        uint32_t at = (batch ? 0 : n * channels) + c;
        dG[at] += g * xh;
        dB[at] += g;
        correctionX[i] += gamma[c] * g * xh / population;
        correctionG[i] += gamma[c] * g / population;
    });
    verifyBuffer(dGamma, dG, "normalization gamma gradient");
    verifyBuffer(dBeta, dB, "normalization beta gradient");
    dx.verify(reference(dx, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
        uint32_t i = group(c, n);
        double g = incoming.get(x, y, c, n) * (batch ? 1.5 : 1.0);
        return (gamma[c] * g - correctionG[i] - normalized(x, y, c, n) * correctionX[i]) /
            std::sqrt(variances[i] + p.epsilon);
    }), "population normalization gradient", half ? 0.001f : 0.00006f);
    if (batch) {
        p.statisticsGradient = 0;
        h.dispatch("cnnNormGradient", p, grid(p.dst), {src.view, incoming.view, dx.view},
            {gb, bb, mean, variance, slopes, dGroupGamma, dGroupBeta, samples});
        dx.verify(reference(dx, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
            return 1.5 * gamma[c] * incoming.get(x, y, c, n) / std::sqrt(variances[c] + p.epsilon);
        }), "fixed-statistics normalization gradient", half ? 0.001f : 0.00006f);
    }
    return elapsed;
}

static void benchmark(Harness& h) {
    std::cout << "512 x 512 x 32, Float32, ms from enqueue through completion\n";
    for (const auto& config : {std::pair{"batch normalization", 32u},
                               std::pair{"group normalization", 8u},
                               std::pair{"instance normalization", 32u}}) {
        bool batch = std::string(config.first) == "batch normalization";
        double ms = testNormalization(h, false, batch, config.second, 512);
        std::cout << config.first << " (forward and backward) " << ms << '\n';
    }
    Image src(h, 512, 512, 32, 1), other(h, 512, 512, 32, 1), dst(h, 512, 512, 32, 1);
    src.pattern(7);
    other.pattern(3);
    src.upload();
    other.upload();
    dst.upload();
    auto scratch = h.buffer(std::vector<float>{0});
    auto report = [](const char* name, double elapsed) { std::cout << name << ' ' << elapsed << '\n'; };
    CNNSoftMaxPass soft{src.source(), other.source(), dst.destination()};
    report("softmax", h.dispatch("cnnSoftMax", soft, {512, 512, 1}, {src.view, dst.view}));
    soft.logarithmic = 1;
    report("log softmax", h.dispatch("cnnSoftMax", soft, {512, 512, 1}, {src.view, dst.view}));
    report("softmax gradient", h.dispatch("cnnSoftMaxGradient", soft, {512, 512, 1}, {src.view, other.view, dst.view}));
    CNNLocalPass local{src.source(), {}, dst.destination(), {0.25f, 0.5f, 1.0f, 1.0f, 0.0f, 1.0f}};
    local.kw = 5;
    local.kh = 1;
    report("cross-channel normalization", h.dispatch("cnnLocalNormalize", local, grid(local.dst), {src.view, dst.view}));
    local.kw = local.kh = 3;
    local.operation = 1;
    report("spatial normalization", h.dispatch("cnnLocalNormalize", local, grid(local.dst), {src.view, dst.view}));
    local.operation = 2;
    report("local contrast normalization", h.dispatch("cnnLocalNormalize", local, grid(local.dst), {src.view, dst.view}));
    CNNArithmeticPass arithmetic{src.source(), other.source(), dst.destination()};
    arithmetic.primaryScale = arithmetic.secondaryScale = 1;
    arithmetic.minimum = -100;
    arithmetic.maximum = 100;
    arithmetic.srcStride = arithmetic.otherStride = 1;
    report("arithmetic", h.dispatch("cnnArithmetic", arithmetic, grid(arithmetic.dst), {src.view, other.view, dst.view}, {scratch}));
    arithmetic.operation = 4;
    report("comparison", h.dispatch("cnnArithmetic", arithmetic, grid(arithmetic.dst), {src.view, other.view, dst.view}, {scratch}));
    arithmetic.operation = 2;
    arithmetic.targetWidth = arithmetic.targetHeight = 512;
    arithmetic.targetChannels = 32;
    arithmetic.targetStrideX = arithmetic.targetStrideY = arithmetic.targetStrideC = 1;
    report("arithmetic gradient", h.dispatch("cnnArithmeticGradient", arithmetic, grid(arithmetic.dst),
        {src.view, other.view, dst.view}, {scratch}));
    CNNDropoutPass dropout{src.source(), dst.destination(), 1, 1, 1, 123, 1};
    dropout.probability = 0.75f;
    dropout.width = dropout.height = 512;
    dropout.channels = 32;
    dropout.clipWidth = dropout.clipHeight = 512;
    dropout.clipCount = dropout.gradientCount = src.count;
    dropout.writeMask = 1;
    auto mask = h.buffer(std::vector<float>(src.data.size()));
    report("dropout", h.dispatch("cnnDropout", dropout, grid(dropout.dst), {src.view, dst.view}, {mask}));
    report("dropout gradient", h.dispatch("cnnDropoutGradient", dropout, grid(dropout.dst), {src.view, dst.view}, {mask}));
    Image reduced(h, 512, 512, 1, 1), row(h, 1, 512, 32, 1);
    reduced.upload();
    row.upload();
    CNNReducePass reduce{src.source(), other.source(), reduced.destination()};
    reduce.axis = 2;
    reduce.width = reduce.height = reduce.otherWidth = reduce.otherHeight = 512;
    reduce.weight = 1;
    report("feature reduction", h.dispatch("cnnReduce", reduce, grid(reduce.dst), {src.view, reduced.view}));
    report("weighted reduction", h.dispatch("cnnReduceBinary", reduce, grid(reduce.dst), {src.view, other.view, reduced.view}));
    reduce.operation = 3;
    reduce.strideX = reduce.strideY = 1;
    report("local correlation", h.dispatch("cnnReduceBinary", reduce, grid(reduce.dst), {src.view, other.view, reduced.view}));
    reduce.operation = 0;
    reduce.axis = 0;
    reduce.dst = row.destination();
    report("row reduction", h.dispatch("cnnReduce", reduce, grid(reduce.dst), {src.view, row.view}));
    CNNGeometryPass geo{src.source(), other.source(), dst.destination()};
    geo.width = geo.height = 512;
    report("slice", h.dispatch("cnnGeometry", geo, grid(geo.dst), {src.view, dst.view}, {scratch}));
    geo.operation = 1;
    report("reshape", h.dispatch("cnnGeometry", geo, grid(geo.dst), {src.view, dst.view}, {scratch}));
    geo.operation = 2;
    report("pad", h.dispatch("cnnGeometry", geo, grid(geo.dst), {src.view, dst.view}, {scratch}));
    geo.clipWidth = geo.clipHeight = 512;
    geo.channelCount = 32;
    geo.regions = src.count;
    report("pad gradient", h.dispatch("cnnPadGradient", geo, grid(geo.dst), {src.view, dst.view}));
    geo.operation = 3;
    geo.src.edge = 1;
    report("resize", h.dispatch("cnnGeometry", geo, grid(geo.dst), {src.view, dst.view}, {scratch}));
    geo.operation = 4;
    geo.regions = 1;
    auto boxes = h.buffer(std::vector<float>{0.125f, 0.125f, 0.75f, 0.75f});
    report("crop and resize", h.dispatch("cnnGeometry", geo, grid(geo.dst), {src.view, dst.view}, {boxes}));
    report("grid sample", h.dispatch("cnnGridSample", geo, grid(geo.dst), {src.view, other.view, dst.view}));
}

int main(int argc, char** argv) {
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        check(argc >= 2 && argc <= 3, "expected shader directory and optional --benchmark");
        auto device = createSystemDefaultDevice();
        check(device != nullptr, "no Metal device");
        DeviceEvents events(device);
        Harness harness{device, device->newCommandQueue(), argv[1], {}};
        testSoftMax(harness);
        std::cout << "PASS softmax and log softmax\n";
        for (bool half : {false, true}) {
            testReduce(harness, half);
            testArithmetic(harness, half);
            testDropout(harness, half);
            testGeometry(harness, half);
            testLocal(harness, half);
            testNormalization(harness, half, true, 6);
            testNormalization(harness, half, false, 2);
            testNormalization(harness, half, false, 6);
            std::cout << "PASS Float" << (half ? 16 : 32) <<
                " reductions, arithmetic, dropout, geometry, and local and population normalization\n";
        }
        if (argc == 3 && std::string(argv[2]) == "--benchmark") benchmark(harness);
    } catch (const std::exception& failure) {
        std::cerr << failure.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}
