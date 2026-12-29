// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#include <indium/indium.hpp>
#include "MPSCNNShaderTypes.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>
#include <cmath>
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
    void dispatch(const std::string& entry, const P& p, Size grid,
                  const std::vector<std::shared_ptr<Texture>>& textures,
                  const std::vector<std::shared_ptr<Buffer>>& buffers = {}) {
        auto& pipeline = pipelines[entry];
        if (!pipeline) pipeline = load(device, directory, entry);
        auto cb = queue->commandBuffer();
        auto encoder = cb->computeCommandEncoder();
        encoder->setComputePipelineState(pipeline);
        encoder->setBytes(&p, sizeof(p), 0);
        for (size_t i = 0; i < textures.size(); ++i) encoder->setTexture(textures[i], i);
        for (size_t i = 0; i < buffers.size(); ++i) encoder->setBuffer(buffers[i], 0, i + 1);
        encoder->dispatchThreadgroups({(grid.width + 3) / 4, grid.height, grid.depth}, {4, 1, 1});
        encoder->endEncoding();
        complete(cb);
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

static double neuron(int type, double x, double a, double b, double c) {
    switch (type) {
        case 0: return x;
        case 1: case 10: return x < 0 ? a * x : x;
        case 2: return a * x + b;
        case 3: return 1 / (1 + std::exp(-x));
        case 4: return std::clamp(a * x + b, 0.0, 1.0);
        case 5: return a * std::tanh(b * x);
        case 6: return std::abs(x);
        case 7: return a * std::log1p(std::exp(b * x));
        case 8: return x / (1 + std::abs(x));
        case 9: return x < 0 ? a * std::expm1(x) : x;
        case 11: return std::min(x < 0 ? a * x : x, b);
        case 12: return std::pow(a * x + b, c);
        case 13: return c == -1 ? std::exp(a * x + b) : std::pow(c, a * x + b);
        case 14: return std::log(a * x + b) / (c == -1 ? 1 : std::log(c));
        case 15: return 0.5 * x * std::erfc(-x / std::sqrt(2.0));
    }
    throw std::runtime_error("invalid reference neuron");
}

static void testNeuron(Harness& h) {
    for (uint32_t channels : {1u, 2u, 3u, 4u, 9u}) {
        bool half = channels % 2 == 0;
        uint32_t count = channels <= 4 ? 1 : 2;
        Image src(h, 5, 3, channels, count, half, count == 1), dst(h, 7, 5, channels, count, half, count == 1);
        src.pattern(2);
        src.upload();
        CNNNeuronPass p{};
        p.src = src.source();
        p.src.x = -1;
        p.src.y = 1;
        p.dst = dst.destination();
        p.dst.x = 2;
        p.dst.y = 1;
        p.dst.width = 3;
        p.dst.height = 3;
        if (channels == 9) {
            p.src.imageStart = p.dst.image = 1;
            p.dst.count = 1;
            p.src.channelStart = p.dst.channelStart = 4;
            p.src.channels = p.dst.channels = 3;
        }
        auto slopes = h.buffer(std::vector<float>(channels, 0.125f));
        for (uint32_t type = 0; type < 16; ++type) {
            p.activation = {type, 0.375f, type == 4 ? 0.42f : 1.5f, 2.0f};
            std::fill(dst.data.begin(), dst.data.end(), sentinel);
            dst.upload();
            auto expected = reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                auto a = type == 10 ? 0.125f : p.activation.a;
                return neuron(type, src.get(x - 1, y + 1, c + p.src.channelStart, n + p.src.imageStart),
                    a, p.activation.b, p.activation.c);
            });
            h.dispatch("cnnNeuron", p, grid(p.dst), {src.view, dst.view}, {slopes});
            dst.verify(expected, ("neuron type " + std::to_string(type)).c_str(), half ? 0.001f : 0.00006f);
        }
    }
    Image src(h, 5, 3, 5, 2), incoming(h, 5, 3, 5, 2), dst(h, 5, 3, 5, 2);
    src.pattern(4);
    incoming.pattern(5);
    src.upload();
    incoming.upload();
    CNNNeuronPass p{};
    p.src = incoming.source();
    p.original = src.source();
    p.dst = dst.destination();
    auto slopes = h.buffer(std::vector<float>(5, 0.125f));
    for (uint32_t type = 0; type < 16; ++type) {
        p.activation = {type, 0.375f, type == 4 ? 0.42f : 1.5f, 2};
        auto expected = reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
            double z = src.get(x, y, c, n);
            double a = type == 10 ? 0.125 : p.activation.a;
            double epsilon = 0.00001;
            double derivative = (neuron(type, z + epsilon, a, p.activation.b, 2) -
                                 neuron(type, z - epsilon, a, p.activation.b, 2)) / (2 * epsilon);
            if (z == 0 && type == 9) derivative = 1;
            if (z == 0 && (type == 1 || type == 10 || type == 11)) derivative = a;
            if (z == 1.5 && type == 11) derivative = 0;
            return incoming.get(x, y, c, n) * derivative;
        });
        h.dispatch("cnnNeuronGradient", p, grid(p.dst), {incoming.view, src.view, dst.view}, {slopes});
        dst.verify(expected, "neuron derivative", 0.00008f);
    }
    std::cout << "PASS neurons and derivatives\n";
}

static void testPooling(Harness& h) {
    Image src(h, 5, 3, 5, 2), dst(h, 3, 3, 5, 2), incoming(h, 3, 3, 5, 2), backward(h, 5, 3, 5, 2);
    src.pattern(7);
    incoming.pattern(0);
    src.upload();
    incoming.upload();
    for (uint32_t operation = 0; operation < 3; ++operation) {
        for (uint32_t edge : {0u, 1u}) {
            CNNPoolingPass p{};
            p.src = src.source();
            p.src.windowX = 2;
            p.src.windowY = 3;
            p.src.strideX = 2;
            p.src.dilationX = 2;
            p.src.y = -1;
            p.src.edge = edge;
            p.dst = dst.destination();
            p.operation = operation;
            p.padX = 1;
            p.padY = 2;
            struct Tap { int x, y; float value; bool real; };
            auto window = [&](int x, int y, uint32_t c, uint32_t n) {
                std::vector<Tap> taps;
                for (int dy : {-2, -1, 0}) {
                    for (int dx : {-1, 1}) {
                        int xx = 2 * x + dx, yy = y + dy;
                        bool real = xx >= 0 && xx < 5 && yy >= 0 && yy < 3;
                        if (edge && operation == 2) {
                            xx = std::clamp(xx, 0, 4);
                            yy = std::clamp(yy, 0, 2);
                            real = true;
                        }
                        bool counted = real || !edge || (operation == 1 && xx >= -1 && xx < 6 && yy >= -2 && yy < 5);
                        if (counted) taps.push_back({xx, yy, src.get(xx, yy, c, n), real});
                    }
                }
                return taps;
            };
            auto reduced = [&](const std::vector<Tap>& taps) {
                if (taps.empty()) return 0.0;
                if (operation == 0) {
                    return double(std::max_element(taps.begin(), taps.end(), [](auto a, auto b) { return a.value < b.value; })->value);
                }
                double sum = 0;
                for (auto tap : taps) sum += operation == 1 ? tap.value : tap.value * tap.value;
                return operation == 1 ? sum / taps.size() : std::sqrt(sum);
            };
            auto expected = reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                return reduced(window(x, y, c, n));
            });
            dst.upload();
            h.dispatch("cnnPool", p, grid(p.dst), {src.view, dst.view});
            dst.verify(expected, "pooling result");
            p.original = p.src;
            p.src = incoming.source();
            p.inputWidth = incoming.width;
            p.inputHeight = incoming.height;
            p.dst = backward.destination();
            auto grad = reference(backward, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                double sum = 0;
                for (int yy = 0; yy < 3; ++yy) {
                    for (int xx = 0; xx < 3; ++xx) {
                        auto taps = window(xx, yy, c, n);
                        if (taps.empty()) continue;
                        float upstream = incoming.get(xx, yy, c, n);
                        if (operation == 0) {
                            auto winner = std::max_element(taps.begin(), taps.end(), [](auto a, auto b) {
                                return a.value < b.value || (a.value == b.value && !a.real && b.real);
                            });
                            if (winner->real && winner->x == x && winner->y == y) sum += upstream;
                        } else {
                            for (auto tap : taps) {
                                if (tap.real && tap.x == x && tap.y == y) {
                                    double scale = operation == 1 ? 1.0 / taps.size() :
                                        (reduced(taps) == 0 ? 0 : tap.value / reduced(taps));
                                    sum += upstream * scale;
                                }
                            }
                        }
                    }
                }
                return sum;
            });
            backward.upload();
            h.dispatch("cnnPoolGradient", p, grid(p.dst), {incoming.view, src.view, backward.view});
            backward.verify(grad, "pooling gradient");
        }
    }
    std::cout << "PASS pooling and gradients\n";
}

static void testUpsampling(Harness& h) {
    Image src(h, 3, 1, 6, 2), dst(h, 9, 2, 6, 2), incoming(h, 9, 2, 6, 2), backward(h, 3, 1, 6, 2);
    src.pattern(7);
    incoming.pattern(8);
    src.upload();
    incoming.upload();
    for (uint32_t mode = 0; mode < 3; ++mode) {
        CNNUpsamplingPass p{src.source(), dst.destination(), 3, 2, 3, 1, 9, 2, mode != 0, mode == 2, 0, 0};
        // Without aligned corners the forward filter samples x / 3 and the gradient half-pixel
        // positions, both with zero beyond the image; the one input row then has a weight below 1.
        auto coefficient = [mode](int source, int destination, bool gradient) {
            if (mode == 0) return destination / 3 == source ? 1.0 : 0.0;
            double index = mode == 2 ? std::clamp(destination / 4.0, 0.0, 2.0)
                                     : gradient ? (destination - 1) / 3.0 : destination / 3.0;
            return std::max(0.0, 1 - std::abs(index - source));
        };
        auto expected = reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
            double sum = 0;
            for (int i = 0; i < 3; ++i) sum += coefficient(i, x, false) * src.get(i, 0, c, n);
            return mode == 1 ? sum * (1 - y / 2.0) : sum;
        });
        dst.upload();
        h.dispatch("cnnUpsampling", p, grid(p.dst), {src.view, dst.view});
        dst.verify(expected, "upsampling result");
        p.src = incoming.source();
        p.dst = backward.destination();
        auto grad = reference(backward, p.dst, [&](int x, int, uint32_t c, uint32_t n) {
            double sum = 0;
            for (int b = 0; b < 2; ++b) {
                const double row = mode == 1 ? 0.75 : 1;
                for (int a = 0; a < 9; ++a) sum += row * coefficient(x, a, true) * incoming.get(a, b, c, n);
            }
            return sum;
        });
        backward.upload();
        h.dispatch("cnnUpsamplingGradient", p, grid(p.dst), {incoming.view, backward.view});
        backward.verify(grad, "upsampling gradient");
    }
    std::cout << "PASS upsampling and gradients\n";
}

static void testGram(Harness& h) {
    Image source(h, 5, 3, 5, 2), gram(h, 5, 1, 5, 2), gradient(h, 5, 1, 5, 2), result(h, 5, 3, 5, 2);
    source.pattern(1);
    gradient.pattern(4);
    source.upload();
    gradient.upload();
    gram.upload();
    result.upload();
    CNNGramPass p{source.source(), {}, gram.destination(), 0.25f};
    auto ref = reference(gram, p.dst, [&](int x, int, uint32_t c, uint32_t n) {
        double product = 0;
        for (int j = 0; j < 3; ++j) {
            for (int i = 0; i < 5; ++i) product += source.get(i, j, x, n) * source.get(i, j, c, n);
        }
        return product / 4;
    });
    h.dispatch("cnnGram", p, grid(p.dst), {source.view, gram.view});
    gram.verify(ref, "Gram matrix");
    p.src = gradient.source();
    p.original = source.source();
    p.dst = result.destination();
    ref = reference(result, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
        double product = 0;
        for (int k = 0; k < 5; ++k) product += source.get(x, y, k, n) * (gradient.get(k, 0, c, n) + gradient.get(c, 0, k, n));
        return product / 4;
    });
    h.dispatch("cnnGramGradient", p, grid(p.dst), {gradient.view, source.view, result.view});
    result.verify(ref, "Gram matrix gradient");
    std::cout << "PASS Gram matrices and gradients\n";
}

static void testConvolution(Harness& h) {
    auto slopes = h.buffer(std::vector<float>{0});
    for (uint32_t mode = 0; mode < 6; ++mode) {
        uint32_t inputs = mode == 1 ? 8 : mode == 5 ? 35 : 5;
        uint32_t outputs = mode == 1 ? 8 : mode == 2 ? 10 : mode == 3 ? 12 : 3;
        uint32_t groups = mode == 1 ? 2 : 1, multiplier = mode == 2 ? 2 : 0, scale = mode == 3 ? 2 : 1;
        uint32_t actual = outputs / (scale * scale);
        uint32_t depth = multiplier ? 1 : inputs / groups;
        Image src(h, 5, 3, inputs, 2), dst(h, 7, 5, actual + 4, 2);
        src.pattern(2);
        src.upload();
        CNNConvolutionPass p{};
        p.src = src.source();
        p.src.windowX = 2;
        p.src.windowY = 3;
        p.src.strideX = 2;
        p.src.dilationX = 2;
        p.src.x = 1;
        p.src.y = 1;
        p.dst = dst.destination();
        p.dst.channelStart = 4;
        p.dst.channels = actual;
        p.dst.x = p.dst.y = 1;
        p.dst.width = 5;
        p.dst.height = 3;
        p.inputs = inputs;
        p.outputs = outputs;
        p.groups = groups;
        p.multiplier = multiplier;
        p.subPixel = scale;
        p.transposed = mode == 4;
        p.kernelX = -2;
        p.kernelY = 1;
        p.activation = {2, 0.5f, 0.25f, 0};
        std::vector<float> weights(outputs * 6 * depth);
        for (size_t i = 0; i < weights.size(); ++i) weights[i] = float(int((i * 3) % 17) - 8) / 16;
        std::vector<uint32_t> binaryWeights(outputs * 6 * ((inputs + 31) / 32));
        for (size_t i = 0; i < binaryWeights.size(); ++i) binaryWeights[i] = 0x92ac010fu ^ uint32_t(i * 1237111);
        std::vector<float> terms(outputs + (mode == 5 ? inputs * 2 + outputs : 0));
        for (uint32_t i = 0; i < outputs; ++i) terms[i] = float(i) / 32;
        if (mode == 5) {
            p.inputBias = outputs;
            p.inputScale = outputs + inputs;
            p.outputScale = outputs + inputs * 2;
            std::fill_n(terms.begin() + p.inputBias, inputs, 0.25f);
            std::fill_n(terms.begin() + p.inputScale, inputs, 0.5f);
            std::fill_n(terms.begin() + p.outputScale, outputs, 0.75f);
            p.beta = 1;
        }
        auto weightBuffer = mode == 5 ? h.buffer(binaryWeights) : h.buffer(weights);
        auto termBuffer = h.buffer(terms);
        for (uint32_t binary = 0; binary < (mode == 5 ? 3u : 1u); ++binary) {
            p.type = mode == 5 ? binary + 1 : 0;
            auto expected = reference(dst, p.dst, [&](int x, int y, uint32_t c, uint32_t n) {
                unsigned out = c + actual * (scale * (y % scale) + x % scale);
                double sum = 0, absolute = 0;
                for (int j = 0; j < 3; ++j) {
                    for (int i = 0; i < 2; ++i) {
                        int sx = (x / int(scale)) * 2 + 2 * i, sy = y / int(scale) + j;
                        if (mode == 4) {
                            sx = x - 1 + 2 * i;
                            if (sx % 2) continue;
                            sx /= 2;
                            sy = y + 1 + j;
                        }
                        for (unsigned f = 0; f < depth; ++f) {
                            unsigned first = multiplier ? out / multiplier : (out / (outputs / groups)) * depth;
                            double v = src.get(sx, sy, first + f, n);
                            if (mode == 5) {
                                auto base = (out * 6 + j * 2 + i) * ((inputs + 31) / 32);
                                bool positive = (binaryWeights[base + f / 32] >> (f % 32)) & 1;
                                v = (v + 0.25) / 2;
                                absolute += std::abs(v);
                                if (binary == 0) sum += positive ? v : -v;
                                else if (binary == 1) sum += positive == (v >= 0) ? 1 : -1;
                                else if (positive && v >= 0) sum += 1;
                            } else {
                                sum += v * weights[(out * 6 + j * 2 + i) * depth + f];
                            }
                        }
                    }
                }
                if (mode == 5) sum *= absolute / (6 * inputs) * 0.75;
                return (sum + terms[out]) * 0.5 + 0.25;
            });
            std::fill(dst.data.begin(), dst.data.end(), sentinel);
            dst.upload();
            h.dispatch("cnnConvolution", p, grid(p.dst), {src.view, dst.view}, {weightBuffer, termBuffer, slopes});
            dst.verify(expected, ("convolution mode " + std::to_string(mode)).c_str());
        }
    }

    for (bool transpose : {false, true}) {
        Image src(h, 5, 3, 5, 2), incoming(h, 5, 3, 3, 2), dx(h, 5, 3, 5, 2);
        src.pattern(7);
        incoming.pattern(17);
        src.upload();
        incoming.upload();
        dx.upload();
        CNNConvolutionPass p{};
        p.src = src.source();
        p.src.windowX = 2;
        p.src.windowY = 3;
        p.src.strideX = 2;
        p.src.dilationY = 2;
        p.src.x = 1;
        p.src.edge = transpose ? 0 : 1;
        p.original = incoming.source();
        p.dst = dx.destination();
        p.inputs = 5;
        p.outputs = 3;
        p.groups = p.subPixel = 1;
        p.gradientWidth = 5;
        p.gradientHeight = 3;
        p.gradientCount = 2;
        p.transposed = transpose;
        p.kernelX = -2;
        constexpr unsigned weightCount = 90;
        std::vector<float> weights(weightCount);
        for (size_t i = 0; i < weights.size(); ++i) weights[i] = float(int(i % 11) - 5) / 8;
        auto w = h.buffer(weights);
        auto dw = h.buffer(std::vector<float>(weights.size(), sentinel));
        auto db = h.buffer(std::vector<float>(p.outputs, sentinel));
        std::vector<float> dwRef(weights.size()), dbRef(p.outputs);
        std::vector<float> dxRef(dx.data.size());
        for (uint32_t n = 0; n < 2; ++n) {
            for (int y = 0; y < 3; ++y) {
                for (int x = 0; x < 5; ++x) {
                    for (uint32_t c = 0; c < p.outputs; ++c) {
                        float e = incoming.get(x, y, c, n);
                        dbRef[c] += e;
                        for (int j = 0; j < 3; ++j) {
                            for (int i = 0; i < 2; ++i) {
                                int xx = x * 2 + i, yy = y - 2 + 2 * j;
                                if (transpose) {
                                    xx = x - 1 + i;
                                    if (xx % 2) continue;
                                    xx /= 2;
                                    if (xx < 0 || xx >= 5 || yy < 0 || yy >= 3) continue;
                                } else {
                                    xx = std::clamp(xx, 0, 4);
                                    yy = std::clamp(yy, 0, 2);
                                }
                                for (uint32_t f = 0; f < p.inputs; ++f) {
                                    uint32_t index = ((c * 3 + j) * 2 + i) * 5 + f;
                                    dxRef[((n * 3 + yy) * 5 + xx) * 5 + f] += weights[index] * e;
                                    dwRef[index] += src.get(xx, yy, f, n) * e;
                                }
                            }
                        }
                    }
                }
            }
        }
        h.dispatch("cnnConvolutionDataGradient", p, grid(p.dst), {incoming.view, dx.view}, {w});
        dx.verify(dxRef, "convolution data gradient");
        for (int repeat = 1; repeat <= 2; ++repeat) {
            h.dispatch("cnnConvolutionWeightGradient", p, {weights.size() + p.outputs, 1, 1}, {src.view, incoming.view}, {dw, db});
            for (size_t i = 0; i < dwRef.size(); ++i) {
                check(std::abs(static_cast<float*>(dw->contents())[i] - repeat * dwRef[i]) < 0.00006f, "convolution weight gradient");
            }
            for (size_t i = 0; i < dbRef.size(); ++i) {
                check(std::abs(static_cast<float*>(db->contents())[i] - repeat * dbRef[i]) < 0.00006f, "convolution bias gradient");
            }
            p.addGradient = 1;
        }
    }
    std::vector<float> input{0.3758f, -0.75f, 0.0000000596046448f, 0.7048f, 127.999f, 65520.0f};
    auto before = h.buffer(input);
    auto after = h.buffer(std::vector<float>(input.size(), sentinel));
    std::array<uint32_t, 2> params{uint32_t(input.size()), 1};
    h.dispatch("cnnReloadWeights", params, {input.size(), 1, 1}, {}, {before, after});
    for (size_t i = 0; i < input.size(); ++i) {
        check(static_cast<float*>(after->contents())[i] == float(_Float16(input[i])), "reload half weights");
    }
    std::cout << "PASS convolution, transpose, subpixel, grouped, depthwise, binary, gradients and weight reload\n";
}

int main(int argc, char** argv) {
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        check(argc == 2, "expected shader directory");
        auto device = createSystemDefaultDevice();
        check(device != nullptr, "no Metal device");
        DeviceEvents events(device);
        Harness harness{device, device->newCommandQueue(), argv[1], {}};
        testNeuron(harness);
        testPooling(harness);
        testUpsampling(harness);
        testGram(harness);
        testConvolution(harness);
    } catch (const std::exception& failure) {
        std::cerr << failure.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}
