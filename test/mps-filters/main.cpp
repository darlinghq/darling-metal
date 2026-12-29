// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

#include <indium/indium.hpp>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <chrono>
#include <cstdint>
#include <fstream>
#include <functional>
#include <iostream>
#include <iterator>
#include <map>
#include <numeric>
#include <set>
#include <stdexcept>
#include <thread>
#include <type_traits>
#include <vector>

using namespace Indium;

static void check(bool passed, const char* message) {
    if (!passed) {
        throw std::runtime_error(message);
    }
}

static void near(float result, float expected, const char* test, float tolerance = 0.0002f) {
    if (result != expected && !(std::abs(result - expected) <= tolerance)) {
        throw std::runtime_error(std::string(test) + " expected " + std::to_string(expected) +
                                 ", got " + std::to_string(result));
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
    const std::map<std::string, TextureAccessType> modes{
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
        binding.textureAccessType = modes.at(access);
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
        throw std::runtime_error(name + " could not create pipeline");
    }
    return pipeline;
}

using TextureRef = std::shared_ptr<Texture>;
using BufferRef = std::shared_ptr<Buffer>;
using Pixel = std::array<float, 4>;
using PixelFunction = std::function<float(int, int, int)>;

class Fixture {
public:
    Fixture(std::shared_ptr<Device> device, const std::string& directory)
        : device(device), queue(device->newCommandQueue()) {
        std::ifstream entries(directory + "/entries");
        std::string name;
        while (entries >> name) {
            pipelines[name] = load(device, directory, name);
        }
        check(!pipelines.empty(), "no filter pipelines were compiled");
    }

    TextureRef texture(unsigned width, unsigned height, PixelFormat format = PixelFormat::RGBA32Float,
                       unsigned slices = 1, bool mipmapped = false) const {
        auto descriptor = TextureDescriptor::texture2DDescriptor(format, width, height, mipmapped);
        descriptor.textureType = slices == 1 ? TextureType::e2D : TextureType::e2DArray;
        descriptor.arrayLength = slices;
        descriptor.resourceOptions = ResourceOptions::StorageModeShared;
        descriptor.usage = TextureUsage::ShaderRead | TextureUsage::ShaderWrite | TextureUsage::PixelFormatView;
        auto texture = device->newTexture(descriptor);
        check(bool(texture), "filter texture allocation");
        return texture;
    }

    BufferRef buffer(size_t length) const {
        auto buffer = device->newBuffer(length, ResourceOptions::StorageModeShared);
        check(bool(buffer), "filter buffer allocation");
        return buffer;
    }

    void beginSequence() {
        check(!sequence, "a command sequence is already active");
        sequence = queue->commandBuffer();
    }

    void endSequence() {
        check(bool(sequence), "no active command sequence");
        sequence->commit();
        sequence->waitUntilCompleted();
        sequence.reset();
    }

    template<typename Pass>
    void run(const std::string& name, const Pass& pass, unsigned width, unsigned height,
             std::initializer_list<TextureRef> textures, std::initializer_list<BufferRef> buffers = {}) {
        auto command = sequence ? sequence : queue->commandBuffer();
        auto encoder = command->computeCommandEncoder();
        encoder->setComputePipelineState(pipelines.at(name));
        encoder->setBytes(&pass, sizeof(pass), 0);
        unsigned index = 0;
        for (auto& texture : textures) {
            encoder->setTexture(texture, index++);
        }
        index = 1;
        for (auto& buffer : buffers) {
            encoder->setBuffer(buffer, 0, index++);
        }
        encoder->dispatchThreadgroups({(width + 3) / 4, height, 1}, {4, 1, 1});
        encoder->endEncoding();
        if (!sequence) {
            command->commit();
            command->waitUntilCompleted();
        }
        dispatched.insert(name);
    }

    bool has(const std::string& entry) const {
        return pipelines.count(entry) != 0;
    }

    void checkCoverage() const {
        for (const auto& entry : pipelines) {
            check(dispatched.count(entry.first) != 0, entry.first.c_str());
        }
        std::cout << "PASS executed all " << dispatched.size() << " filter entry points\n";
    }

private:
    std::shared_ptr<Device> device;
    std::shared_ptr<CommandQueue> queue;
    std::shared_ptr<CommandBuffer> sequence;
    std::map<std::string, std::shared_ptr<ComputePipelineState>> pipelines;
    std::set<std::string> dispatched;
};

template<typename Component = float>
static void fill(TextureRef texture, unsigned components, const PixelFunction& function, unsigned slice = 0) {
    unsigned width = texture->width(), height = texture->height();
    std::vector<Component> pixels(width * height * components);
    for (unsigned y = 0; y < height; ++y) {
        for (unsigned x = 0; x < width; ++x) {
            for (unsigned c = 0; c < components; ++c) {
                pixels[(y * width + x) * components + c] = Component(function(x, y, c));
            }
        }
    }
    texture->replaceRegion(Region::make2D(0, 0, width, height), 0, slice, pixels.data(),
                           width * components * sizeof(Component), pixels.size() * sizeof(Component));
}

template<typename Component = float>
static void expect(TextureRef texture, unsigned components, const PixelFunction& reference, const char* name,
                   float tolerance = 0.0002f, unsigned slice = 0) {
    unsigned width = texture->width(), height = texture->height();
    std::vector<Component> pixels(width * height * components);
    texture->getBytes(Region::make2D(0, 0, width, height), 0, slice, pixels.data(),
                      width * components * sizeof(Component), pixels.size() * sizeof(Component));
    for (unsigned y = 0; y < height; ++y) {
        for (unsigned x = 0; x < width; ++x) {
            for (unsigned c = 0; c < components; ++c) {
                near(float(pixels[(y * width + x) * components + c]), reference(x, y, c), name, tolerance);
            }
        }
    }
}

struct FilterRegion {
    uint32_t width, height, x, y;
    int32_t dx, dy;
    uint32_t edge, kind;
};

static float pattern(int x, int y, int c) {
    return (3 * x + 5 * y + 2 * c - 7) * 0.125f;
}

static float sentinel(int, int, int) {
    return -17.0f;
}

static float sample(const PixelFunction& source, int x, int y, int c, int width, int height, unsigned edge) {
    auto coordinate = [edge](int position, int size) {
        if (edge < 1 || edge > 4) return position;
        if (edge == 1 || edge == 4) return std::clamp(position, 0, size - 1);
        while (position < 0 || position >= size) {
            int repeat = edge == 3;
            position = position < 0 ? -position - repeat : 2 * (size - 1) - position + repeat;
        }
        return position;
    };
    x = coordinate(x, width);
    y = coordinate(y, height);
    return x >= 0 && x < width && y >= 0 && y < height ? source(x, y, c) : 0.0f;
}

static void testPointAndArithmetic(Fixture& f) {
    struct PointPass { FilterRegion region; float threshold, maximum, red, green, blue; uint32_t gray; };
    struct ArithmeticPass {
        float primary, secondary, bias, minimum, maximum;
        int32_t ax, ay, bx, by;
        uint32_t asx, asy, bsx, bsy, width, height, x, y, edgeA, edgeB, op;
    };
    auto src = f.texture(5, 3), other = f.texture(5, 3), dst = f.texture(5, 5);
    fill(src, 4, pattern);
    fill(other, 4, [](int x, int y, int c) { return 1.0f + pattern(x, y, c); });
    for (unsigned kind = 0; kind <= 5; ++kind) {
        unsigned height = kind == 5 ? 4 : 2;
        PointPass pass{{3, height, 1, 1, -1, 0, 2, kind}, 0.125f, 0.75f, 0.299f, 0.587f, 0.114f, 1};
        fill(dst, 4, sentinel);
        f.run("mpsFilterPoint", pass, 3, height, {src, dst});
        expect(dst, 4, [=](int x, int y, int c) {
            if (x < 1 || x > 3 || y < 1 || y >= int(height) + 1) return sentinel(x, y, c);
            if (kind == 5) return sample(pattern, y - 2, x - 1, c, 5, 3, 2);
            float value = 0.299f * sample(pattern, x - 2, y - 1, 0, 5, 3, 2) +
                          0.587f * sample(pattern, x - 2, y - 1, 1, 5, 3, 2) +
                          0.114f * sample(pattern, x - 2, y - 1, 2, 5, 3, 2);
            const float expected[] = {value > 0.125f ? 0.75f : 0.0f, value > 0.125f ? 0.0f : 0.75f,
                                      value > 0.125f ? value : 0.0f, value > 0.125f ? 0.0f : value,
                                      std::min(value, 0.125f)};
            return expected[kind];
        }, "threshold or transpose");
    }
    {
        PointPass pass{{3, 4, 1, 1, -1, 0, 4, 5}, 0.125f, 0.75f, 0.299f, 0.587f, 0.114f, 1};
        fill(dst, 4, sentinel);
        f.run("mpsFilterPoint", pass, 3, 4, {src, dst});
        expect(dst, 4, [=](int x, int y, int c) {
            if (x < 1 || x > 3 || y < 1 || y >= 5) return sentinel(x, y, c);
            return sample(pattern, y - 2, x - 1, c, 5, 3, 4);
        }, "constant edge");
    }
    for (unsigned op = 0; op < 4; ++op) {
        ArithmeticPass pass{2, 0.5f, -0.125f, -2, 3, -1, 0, 2, 0, 1, 1, 0, 1, 3, 2, 1, 1, 3, 1, op};
        fill(dst, 4, sentinel);
        f.run("addImages", pass, 3, 2, {src, other, dst});
        expect(dst, 4, [=](int x, int y, int c) {
            if (x < 1 || x > 3 || y < 1 || y > 2) return sentinel(x, y, c);
            float a = 2 * sample(pattern, (x - 1) - 1, y - 1, c, 5, 3, 3);
            float b = 0.5f * (1 + pattern(2, y - 1, c));
            const float expected[] = {a + b, a - b, a * b, a / b};
            return std::clamp(expected[op] - 0.125f, -2.0f, 3.0f);
        }, "scaled binary arithmetic");
    }

    auto mono = f.texture(5, 3, PixelFormat::R32Float);
    PointPass gray{{5, 3, 0, 0, 0, 0, 0, 0}, 0.125f, 0.75f, 0.25f, 0.5f, 0.25f, 1};
    f.run("mpsFilterPoint", gray, 5, 3, {src, mono});
    expect(mono, 1, [](int x, int y, int) {
        float luminance = (pattern(x, y, 0) + 2 * pattern(x, y, 1) + pattern(x, y, 2)) / 4;
        return luminance > 0.125f ? 0.75f : 0.0f;
    }, "RGB to single-channel threshold");

    for (unsigned channels : {1u, 2u, 3u, 4u, 7u}) {
        unsigned components = channels <= 2 ? channels : 4;
        unsigned layers = 2 * ((channels + 3) / 4);
        PixelFormat format = components == 1 ? PixelFormat::R16Float :
                             components == 2 ? PixelFormat::RG16Float : PixelFormat::RGBA16Float;
        auto array = f.texture(5, 3, format, layers), output = f.texture(5, 3, format, layers);
        for (unsigned layer = 0; layer < layers; ++layer) {
            auto values = [layer](int x, int y, int c) { return pattern(x, y, c) + layer * 0.25f; };
            fill<_Float16>(array, components, values, layer);
            fill<_Float16>(output, components, sentinel, layer);
            auto inputView = array->newTextureView(format, TextureType::e2D, {0, 1}, {layer, 1});
            auto outputView = output->newTextureView(format, TextureType::e2D, {0, 1}, {layer, 1});
            check(inputView && outputView, "array plane views");
            PointPass pass{{3, 2, 1, 1, 0, 0, 0, 4}, 1.0f, 0, 0, 0, 0, 0};
            f.run("mpsFilterPoint", pass, 3, 2, {inputView, outputView});
            expect<_Float16>(output, components, [=](int x, int y, int c) {
                return x >= 1 && x <= 3 && y >= 1 ? std::min(1.0f, values(x - 1, y - 1, c)) : sentinel(x, y, c);
            }, "half image array plane", 0.0002f, layer);
        }
    }
    std::cout << "PASS arithmetic, transpose, thresholds and Float16 array planes\n";
}

static void testWindows(Fixture& f) {
    struct WindowPass { FilterRegion region; uint32_t width, height; float bias; };
    struct SeparablePass { int32_t size; uint32_t kind; int32_t offset; uint32_t width, height, x, y, vertical, edge; };
    auto src = f.texture(5, 3), dst = f.texture(5, 3);
    fill(src, 4, pattern);
    auto weights = f.buffer(9 * sizeof(float));
    const std::array<float, 9> taps{0, 0.25f, 0.5f, -0.5f, 0.125f, 0, 0.25f, -0.125f, 0};
    std::copy(taps.begin(), taps.end(), static_cast<float*>(weights->contents()));
    for (unsigned kind = 0; kind <= 3; ++kind) {
        WindowPass pass{{3, 2, 1, 1, 0, 0, kind == 1 || kind == 2 ? 1u : 3u, kind}, 3, 3, 0.5f};
        fill(dst, 4, sentinel);
        if (kind == 3) f.run("mpsFilterMedian", pass, 3, 2, {src, dst});
        else f.run("mpsFilterWindow", pass, 3, 2, {src, dst}, {weights});
        expect(dst, 4, [=](int x, int y, int c) {
            if (x < 1 || x > 3 || y < 1) return sentinel(x, y, c);
            std::array<float, 9> values{};
            for (int i = 0; i < 9; ++i) {
                values[i] = sample(pattern, x + i % 3 - 2, y + i / 3 - 2, c, 5, 3, kind == 1 || kind == 2 ? 1u : 3u);
            }
            if (kind == 0) return std::inner_product(values.begin(), values.end(), taps.begin(), 0.5f);
            if (kind == 3) {
                std::nth_element(values.begin(), values.begin() + 4, values.end());
                return values[4];
            }
            for (int i = 0; i < 9; ++i) values[i] += kind == 1 ? -taps[i] : taps[i];
            return kind == 1 ? *std::max_element(values.begin(), values.end()) : *std::min_element(values.begin(), values.end());
        }, "window convolution, morphology or median");
    }
    auto temp = f.texture(3, 3);
    for (unsigned kind = 0; kind < 4; ++kind) {
        SeparablePass first{3, kind, -1, 3, 3, 0, 0, 0, 1};
        SeparablePass second{3, kind, 0, 3, 2, 1, 1, 1, 1};
        fill(dst, 4, sentinel);
        f.run("filterWindow", first, 3, 3, {src, temp});
        f.run("filterWindow", second, 3, 2, {temp, dst});
        expect(dst, 4, [=](int x, int y, int c) {
            if (x < 1 || x > 3 || y < 1) return sentinel(x, y, c);
            float sum = 0, count = 0;
            float extreme = kind == 2 ? -INFINITY : INFINITY;
            for (int dy = -1; dy <= 1; ++dy) {
                for (int dx = -1; dx <= 1; ++dx) {
                    float value = sample(pattern, x - 2 + dx, y - 1 + dy, c, 5, 3, 1);
                    float weight = kind == 1 ? (2 - std::abs(dx)) * (2 - std::abs(dy)) : 1;
                    sum += weight * value;
                    count += weight;
                    extreme = kind == 2 ? std::max(extreme, value) : std::min(extreme, value);
                }
            }
            return kind < 2 ? sum / count : extreme;
        }, "separable box, tent or area extreme");
    }
    std::cout << "PASS convolution, box, tent, median and morphology\n";
}

static void testReductions(Fixture& f, const std::string& only = {}) {
    struct ReducePass { FilterRegion region; int32_t x, y; uint32_t width, height; };
    struct ScanPass { FilterRegion region; float limit; uint32_t vertical; };
    auto src = f.texture(5, 3), dst = f.texture(5, 3), temp = f.texture(5, 3);
    fill(src, 4, pattern);
    if (only.empty() || only == "reduce") for (unsigned kind = 0; kind <= 10; ++kind) {
        ReducePass pass{{4, 3, 1, 0, 1, -1, 0, kind}, 1, 0, 3, 3};
        fill(dst, 4, sentinel);
        f.run("mpsFilterReduce", pass, 4, 3, {src, dst});
        expect(dst, 4, [=](int x, int y, int c) {
            if (x == 0) return sentinel(x, y, c);
            std::vector<float> values;
            if (kind < 4) {
                if (y != 0 || x > 3) return sentinel(x, y, c);
                for (int j = 0; j < 3; ++j) values.push_back(pattern(x, j, c));
            } else if (kind < 8) {
                if (x != 1) return sentinel(x, y, c);
                for (int i = 1; i < 4; ++i) values.push_back(pattern(i, y, c));
            } else {
                if (y != 0 || x > (kind == 8 ? 1 : 2)) return sentinel(x, y, c);
                for (int j = 0; j < 3; ++j) {
                    for (int i = 1; i < 4; ++i) values.push_back(pattern(i, j, c));
                }
            }
            float sum = std::accumulate(values.begin(), values.end(), 0.0f);
            float mean = sum / values.size();
            float min = *std::min_element(values.begin(), values.end());
            float max = *std::max_element(values.begin(), values.end());
            if (kind == 8) return mean;
            if (kind == 10) return x == 1 ? min : max;
            if (kind == 9) {
                float var = 0;
                for (float v : values) var += (v - mean) * (v - mean);
                return x == 1 ? mean : var / values.size();
            }
            const float answers[] = {max, mean, min, sum};
            return answers[kind % 4];
        }, "row, column or image reduction");
    }
    if (only.empty() || only == "integral") for (uint32_t square : {0, 1}) {
        ScanPass horizontal{{4, 3, 0, 0, 0, 0, 0, square}, 0, 0};
        ScanPass vertical{{4, 3, 1, 0, 0, 0, 0, square}, 0, 1};
        fill(dst, 4, sentinel);
        f.run("mpsFilterIntegral", horizontal, 4, 3, {src, temp});
        f.run("mpsFilterIntegral", vertical, 4, 3, {temp, dst});
        expect(dst, 4, [=](int x, int y, int c) {
            if (!x) return sentinel(x, y, c);
            float sum = 0;
            for (int j = 0; j < y; ++j) {
                for (int i = 0; i < x - 1; ++i) {
                    float v = pattern(i, j, c);
                    sum += square ? v * v : v;
                }
            }
            return sum;
        }, "integral or squared integral");
    }

    if (!only.empty() && only != "distance") return;
    auto points = [](int x, int y, int c) { return x == c && y == 1 ? 1.0f : 0.0f; };
    fill(src, 4, points);
    ScanPass horizontal{{4, 3, 0, 0, 1, 0, 0, 0}, 2.5f, 0};
    ScanPass vertical{{4, 2, 1, 1, 0, 0, 0, 0}, 2.5f, 1};
    fill(dst, 4, sentinel);
    f.run("mpsFilterDistance", horizontal, 4, 3, {src, temp});
    f.run("mpsFilterDistance", vertical, 4, 2, {temp, dst});
    auto reference = [](int x, int y, int c) -> float {
        float distance = std::hypot(float(x - c), float(y - 2));
        if (!x || !y) return sentinel(x, y, c);
        return distance > 2.5f ? INFINITY : distance;
    };
    expect(dst, 4, reference, "Euclidean distance cutoff");
    struct DistancePass { FilterRegion region; float limit; uint32_t width, height, channels; };
    DistancePass distance{{4, 2, 1, 1, 1, 0, 0, 0}, 2.5f, 5, 3, 4};
    auto rows = f.buffer(4 * 3 * sizeof(Pixel)), envelope = f.buffer(4 * 3 * 4 * 2 * sizeof(uint32_t));
    fill(dst, 4, sentinel);
    f.beginSequence();
    f.run("mpsDistanceRows", distance, 3, 1, {src}, {rows});
    f.run("mpsDistanceColumns", distance, 4, 1, {dst}, {rows, envelope});
    f.endSequence();
    expect(dst, 4, reference, "linear Euclidean distance");
    std::cout << "PASS reductions, statistics, integral images and distance transform\n";
}

static void testExistingFilters(Fixture& f) {
    struct BlurPass { float sigma; int32_t radius; uint32_t width, height; int32_t offset; uint32_t x, y, vertical, edge; };
    struct ScalePass { float origin, inverseScale, filterWidth; uint32_t width, height, x, y, vertical, lanczos, edge; };
    struct ConvertPass { float r, g, b; int32_t dx, dy; uint32_t width, height, x, y, srcAlpha, destAlpha, edge; };
    struct GuidedPass { int32_t before, after; uint32_t combined, gray, weighted; float epsilon, scale, offset; };
    auto src = f.texture(5, 3), dst = f.texture(5, 3), temp = f.texture(5, 3);
    auto impulse = [](int x, int y, int c) { return x == 2 && y == 1 ? 2.0f + c : 0.0f; };
    fill(src, 4, impulse);
    f.beginSequence();
    f.run("blurImage", BlurPass{1, 2, 5, 3, 0, 0, 0, 0, 0}, 5, 3, {src, temp});
    f.run("blurImage", BlurPass{1, 2, 5, 3, 0, 0, 0, 1, 0}, 5, 3, {temp, dst});
    f.endSequence();
    double normal = 1 + 2 * (std::exp(-0.5) + std::exp(-2.0));
    expect(dst, 4, [=](int x, int y, int c) {
        return (2 + c) * std::exp(-0.5 * ((x - 2) * (x - 2) + (y - 1) * (y - 1))) / (normal * normal);
    }, "Gaussian impulse response");

    fill(src, 4, pattern);
    for (unsigned lanczos : {0, 1}) {
        float shift = lanczos ? 0.0f : 0.25f;
        f.run("scaleImage", ScalePass{shift, 1, 1, 5, 3, 0, 0, 0, lanczos, 1}, 5, 3, {src, temp});
        f.run("scaleImage", ScalePass{0, 1, 1, 5, 3, 0, 0, 1, lanczos, 1}, 5, 3, {temp, dst});
        expect(dst, 4, [=](int x, int y, int c) {
            return pattern(x, y, c) * (1 - shift) + pattern(std::min(x + 1, 4), y, c) * shift;
        }, "resampling");
    }
    fill(src, 4, [](int x, int y, int c) { return c == 3 ? 0.5f : pattern(x, y, c); });
    f.run("convertImage", ConvertPass{0.25f, 0.5f, 1.0f, 0, 0, 5, 3, 0, 0, 0, 1, 0}, 5, 3, {src, dst});
    expect(dst, 4, [](int x, int y, int c) {
        Pixel background{0.25f, 0.5f, 1.0f, 1.0f};
        return c == 3 ? 1.0f : (pattern(x, y, c) + background[c]) / 2;
    }, "alpha conversion over an opaque background");

    auto guide = f.texture(5, 3), a = f.texture(5, 3), b = f.texture(5, 3), av = f.texture(5, 3);
    fill(guide, 4, [](int, int, int) { return 0.5f; });
    fill(src, 4, pattern);
    GuidedPass guidePass{1, 1, 0, 0, 0, 0.001f, 1.5f, -0.25f};
    f.run("guidedRegress", guidePass, 5, 3, {src, guide, guide, a, b});
    f.run("guidedAverage", guidePass, 5, 3, {a, av});
    f.run("guidedAverage", guidePass, 5, 3, {b, temp});
    f.run("guidedReconstruct", guidePass, 5, 3, {guide, av, temp, dst});
    auto average = [](const PixelFunction& source, int x, int y, int c) {
        float total = 0;
        int count = 0;
        for (int i = std::max(x - 1, 0); i <= std::min(x + 1, 4); ++i) {
            for (int j = std::max(y - 1, 0); j <= std::min(y + 1, 2); ++j) {
                total += source(i, j, c);
                ++count;
            }
        }
        return total / count;
    };
    expect(dst, 4, [=](int x, int y, int c) {
        return 1.5f * average([=](int i, int j, int channel) { return average(pattern, i, j, channel); }, x, y, c) - 0.25f;
    }, "guided filter with constant guide");
    std::cout << "PASS Gaussian blur, resampling, alpha conversion and guided reconstruction\n";
}

static void testEdgesAndPyramids(Fixture& f, const std::string& only = {}) {
    struct EdgePass {
        FilterRegion region;
        float red, green, blue;
        uint32_t gray;
        float low, high;
        uint32_t fast, width, height, channel, channels;
    };
    auto src = f.texture(5, 3), gray = f.texture(5, 3), grad = f.texture(5, 3), dst = f.texture(5, 3);
    if (only != "pyramid") {
        auto step = [](int x, int, int c) { return x < 2 ? 0.0f : 1.0f - c * 0.25f; };
        fill(src, 4, step);
        EdgePass pass{{5, 3, 0, 0, 0, 0, 1, 0}, 0, 1, 0, 1, 0.2f, 0.4f, 0, 5, 3, 0, 1};
        f.run("mpsGray", pass, 5, 3, {src, gray});
        expect(gray, 4, [=](int x, int y, int) { return step(x, y, 1); }, "linear grayscale transform");
        f.run("mpsSobel", pass, 5, 3, {src, dst});
        expect(dst, 4, [](int x, int, int) { return x == 1 || x == 2 ? 3.0f : 0.0f; }, "Sobel step response");
        pass.gray = 0;
        pass.region.kind = 1;
        f.run("mpsSobel", pass, 5, 3, {gray, grad});
        auto labels = f.buffer(30 * sizeof(uint32_t));
        f.beginSequence();
        f.run("mpsCannySuppress", pass, 5, 3, {grad}, {labels});
        f.run("mpsCannyTrace", pass, 1, 1, {}, {labels});
        f.run("mpsCannyOutput", pass, 5, 3, {dst}, {labels});
        f.endSequence();
        expect(dst, 4, [](int x, int, int) { return x == 1 || x == 2 ? 1.0f : 0.0f; }, "Canny keeps both of two equal gradients");

        uint32_t chain[] = {2, 1, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
        std::copy(std::begin(chain), std::end(chain), static_cast<uint32_t*>(labels->contents()));
        f.run("mpsCannyTrace", pass, 1, 1, {}, {labels});
        f.run("mpsCannyOutput", pass, 5, 3, {dst}, {labels});
        expect(dst, 4, [](int x, int y, int) { return y == 0 && x < 3 ? 1.0f : 0.0f; }, "Canny connected weak edges");
        std::copy(std::begin(chain), std::end(chain), static_cast<uint32_t*>(labels->contents()));
        pass.fast = 1;
        f.run("mpsCannyOutput", pass, 5, 3, {dst}, {labels});
        expect(dst, 4, [](int x, int y, int) { return y == 0 && x < 2 ? 1.0f : 0.0f; }, "Canny fast weak-edge tracking");

        auto color = f.texture(5, 5), gradient = f.texture(5, 5), colorEdges = f.texture(5, 5);
        fill(color, 4, [](int x, int y, int c) {
            return c < 2 ? std::clamp(0.5f * ((c == 0 ? x : y) - 1), 0.0f, 1.0f) : 0.5f;
        });
        pass = EdgePass{{5, 5, 0, 0, 0, 0, 1, 1}, 0, 0, 0, 0, 0.2f, 0.4f, 0, 5, 5, 0, 4};
        auto colorLabels = f.buffer(4 * 50 * sizeof(uint32_t));
        f.beginSequence();
        for (unsigned channel = 0; channel < 4; ++channel) {
            pass.channel = channel;
            f.run("mpsSobel", pass, 5, 5, {color, gradient});
            f.run("mpsCannySuppress", pass, 5, 5, {gradient}, {colorLabels});
        }
        f.run("mpsCannyTrace", pass, 4, 1, {}, {colorLabels});
        f.run("mpsCannyOutput", pass, 5, 5, {colorEdges}, {colorLabels});
        f.endSequence();
        expect(colorEdges, 4, [](int x, int y, int c) { return c == 0 ? float(x == 2) : c == 1 ? float(y == 2) : 0.0f; },
               "Canny independent color channels");
    }
    if (only == "canny") return;
    struct PyramidPass { FilterRegion region; int32_t width, height; float bias, scale; };
    auto ramp = [](int x, int y, int c) { return pattern(x, y, c); };
    fill(src, 4, ramp);
    auto level = f.texture(2, 1), detail = f.texture(5, 3), reconstructed = f.texture(5, 3);
    auto weights = f.buffer(9 * sizeof(float));
    const float taps[] = {0.0625f, 0.125f, 0.0625f, 0.125f, 0.25f, 0.125f, 0.0625f, 0.125f, 0.0625f};
    std::copy(std::begin(taps), std::end(taps), static_cast<float*>(weights->contents()));
    f.run("mpsPyramidCopy", PyramidPass{{5, 3, 0, 0, 0, 0, 1, 0}, 0, 0, 0, 0}, 5, 3, {src, dst});
    f.run("reducePyramid", PyramidPass{{2, 1, 0, 0, 0, 0, 1, 0}, 3, 3, 0, 0}, 2, 1, {dst, level}, {weights});
    expect(level, 4, [=](int x, int, int c) {
        float mean = 0;
        for (int i = 0; i < 9; ++i) mean += sample(ramp, x * 2 + i % 3 - 1, i / 3 - 1, c, 5, 3, 1) * taps[i];
        return mean;
    }, "Gaussian pyramid decimation");
    PyramidPass combine{{5, 3, 0, 0, 0, 0, 1, 1}, 3, 3, 0.5f, 0.25f};
    f.run("mpsPyramidCombine", combine, 5, 3, {dst, level, detail}, {weights});
    expect(detail, 4, [=](int x, int y, int c) {
        float expanded = 0;
        for (int tap = 0; tap < 9; ++tap) {
            int u = x + tap % 3 - 1, v = y + tap / 3 - 1;
            if (u % 2 || v % 2) continue;
            int coarse = std::clamp(u / 2, 0, 1);
            for (int weight = 0; weight < 9; ++weight) {
                expanded += taps[tap] * taps[weight] *
                    sample(ramp, coarse * 2 + weight % 3 - 1, weight / 3 - 1, c, 5, 3, 1);
            }
        }
        return 0.5f + 0.25f * (ramp(x, y, c) - expanded);
    }, "Laplacian zero insertion and convolution");
    combine.region.kind = 2;
    f.run("mpsPyramidCombine", combine, 5, 3, {detail, level, reconstructed}, {weights});
    expect(reconstructed, 4, ramp, "Laplacian pyramid reconstruction");
    std::cout << "PASS Sobel, Canny, Gaussian and Laplacian pyramids\n";
}

static void testHistogramAndKeypoints(Fixture& f, bool onlyNormalized = false) {
    struct alignas(16) HistogramPass {
        Pixel low, high, threshold;
        uint32_t bins, channels, first, second, x, y, width, height, normalized, alphaOnly;
    };
    struct alignas(16) ApplyPass {
        Pixel low, high;
        FilterRegion region;
        uint32_t bins, channels, alphaOnly;
    };
    auto src = f.texture(5, 3, PixelFormat::R32Float);
    auto dst = f.texture(5, 3, PixelFormat::R32Float);
    auto range = f.texture(2, 1, PixelFormat::R32Float);
    auto limits = f.texture(2, 1);
    auto tiles = f.buffer(6 * sizeof(Pixel));
    auto values = [](int x, int y, int) { return (x + 5 * y) / 16.0f; };
    auto histogramValues = [=](int x, int y, int c) { return x == 2 && y == 0 ? -0.5f : values(x, y, c); };
    fill(src, 1, histogramValues);
    fill(range, 1, sentinel);
    auto source = f.buffer(16 * sizeof(uint32_t)), desired = f.buffer(8 * sizeof(uint32_t));
    auto table = f.buffer(4 * sizeof(float));
    auto* counts = static_cast<uint32_t*>(source->contents());
    auto* desiredCounts = static_cast<uint32_t*>(desired->contents());
    auto* results = static_cast<float*>(table->contents());
    HistogramPass pass{{0, 0, 0, 0}, {1, 1, 1, 1}, {0, 0, 0, 0}, 4, 1, 8, 1, 1, 0, 3, 3, 0, 0};
    for (unsigned normalized : {0u, 1u}) {
        if (onlyNormalized && !normalized) continue;
        std::fill_n(counts, 16, 41u);
        pass.normalized = normalized;
        pass.low[0] = normalized ? 0.125f : -1.0f;
        pass.high[0] = normalized ? 0.75f : 1.0f;
        pass.threshold[0] = normalized ? -INFINITY : 0.0f;
        f.beginSequence();
        f.run("mpsHistogramClear", pass, 4, 1, {}, {source});
        if (normalized && f.has("mpsHistogramRangeTiles")) {
            f.run("mpsHistogramRangeTiles", pass, 1, 3, {src}, {tiles});
            f.run("mpsHistogramRange", pass, 1, 1, {range, limits}, {tiles});
        }
        f.run("mpsHistogramCount", pass, 3, 3, {src, normalized && f.has("mpsHistogramRange") ? limits : range}, {source});
        f.endSequence();
        if (normalized) {
            expect(range, 1, [](int x, int, int) { return x ? 0.75f : 0.125f; }, "normalized histogram writes its range");
        }
        std::array<uint32_t, 4> expected{};
        for (int y = 0; y < 3; ++y) {
            for (int x = 1; x <= 3; ++x) {
                float pixel = histogramValues(x, y, 0);
                if (!normalized && pixel < 0.0f) continue;
                pixel = normalized ? (pixel - 0.125f) / 0.625f : (pixel + 1.0f) / 2.0f;
                ++expected[std::clamp(int(pixel * 4), 0, 3)];
            }
        }
        check(std::equal(expected.begin(), expected.end(), counts + 8), "histogram bin counts");
        check(counts[7] == 41 && counts[12] == 41, "histogram buffer offset and bounds");
    }
    if (onlyNormalized) return;
    std::array<uint32_t, 4> frequency{1, 2, 3, 4}, target{4, 0, 0, 6};
    fill(src, 1, values);
    pass.low[0] = 0.0f;
    pass.high[0] = 1.0f;
    std::copy(frequency.begin(), frequency.end(), counts + 8);
    std::copy(target.begin(), target.end(), desiredCounts + 1);
    f.run("mpsHistogramCDF", pass, 4, 1, {}, {source, desired, table});
    for (unsigned i = 0; i < 4; ++i) near(results[i], i < 2 ? 0.0f : 1.0f, "histogram specification");
    pass.normalized = 0;
    f.run("mpsHistogramCDF", pass, 4, 1, {}, {source, desired, table});
    f.run("mpsHistogramApply", ApplyPass{pass.low, pass.high, {5, 3, 0, 0, 0, 0, 0, 0}, 4, 1, 0}, 5, 3, {src, dst}, {table});
    expect(dst, 1, [=](int x, int y, int c) {
        unsigned bin = unsigned(values(x, y, c) * 4);
        return std::accumulate(frequency.begin(), frequency.begin() + bin + 1, 0.0f) / 10;
    }, "histogram equalization");

    struct KeypointPass { uint32_t regions, capacity, countOffset, dataOffset; float minimum; };
    auto regions = f.buffer(8 * sizeof(uint32_t)), keypoints = f.buffer(20 * sizeof(uint32_t));
    const uint32_t bounds[] = {0, 0, 5, 3, 0, 0, 3, 1};
    std::copy(std::begin(bounds), std::end(bounds), static_cast<uint32_t*>(regions->contents()));
    auto* keypointData = static_cast<uint32_t*>(keypoints->contents());
    std::fill_n(keypointData, 20, 0x87654321u);
    auto keypointImage = f.texture(5, 3, PixelFormat::R8Unorm);
    fill<uint8_t>(keypointImage, 1, [&](int x, int y, int c) { return std::round(values(x, y, c) * 255.0f); });
    f.run("mpsFindKeypoints", KeypointPass{2, 2, 8, 8, 0.25f}, 2, 1, {keypointImage}, {regions, source, keypoints});
    check(counts[8] == 2 && counts[9] == 0, "keypoint count and threshold");
    check(keypointData[8] == 4u && keypointData[10] == (1u << 16), "keypoint coordinates in scan order");
    near(static_cast<float*>(keypoints->contents())[9], std::round(values(4, 0, 0) * 255.0f), "keypoint value");
    check(keypointData[7] == 0x87654321u && keypointData[12] == 0x87654321u, "keypoint output bounds");
    std::cout << "PASS histograms, cumulative transforms and keypoint thresholding\n";
}

static void testCopies(Fixture& f) {
    struct CopyPass { uint32_t width, height, channels, firstChannel, slice, base, planar, type; };
    auto src = f.texture(5, 3, PixelFormat::RGBA16Float), dst = f.texture(5, 3, PixelFormat::RGBA16Float);
    auto buffer = f.buffer(64 * sizeof(_Float16));
    auto* row = static_cast<_Float16*>(buffer->contents());
    fill<_Float16>(src, 4, pattern);
    for (uint32_t planar : {0, 1}) {
        std::fill_n(row, 64, _Float16(-42.0f));
        CopyPass pass{5, 3, 3, 1, 0, 32, planar, 0x10000010};
        f.run("mpsCopyToMatrix", pass, 5, 3, {src}, {buffer});
        check(float(row[1]) == -42 && float(row[47]) == -42, "matrix copy padding");
        for (int y = 0; y < 3; ++y) {
            for (int x = 0; x < 5; ++x) {
                for (int c = 0; c < 3; ++c) {
                    int pixel = 5 * y + x;
                    int element = planar ? 15 * c + pixel : 3 * pixel + c;
                    near(float(row[2 + element]), pattern(x, y, c + 1), "image to Float16 matrix");
                }
            }
        }
        fill<_Float16>(dst, 4, sentinel);
        f.run("mpsCopyToImageView", pass, 5, 3, {dst}, {buffer});
        expect<_Float16>(dst, 4, [](int x, int y, int c) { return c ? pattern(x, y, c) : sentinel(x, y, c); }, "image view copy");
        f.run("mpsCopyToImage", pass, 5, 3, {dst}, {buffer});
        expect<_Float16>(dst, 4, [](int x, int y, int c) { return c ? pattern(x, y, c) : 0.0f; }, "matrix to image");
    }
    std::cout << "PASS planar and interleaved matrix transfers and view preservation\n";
}

struct LinePass {
    uint32_t width, height, x, y, detail, minimum, capacity, endpointWord;
    float gradientThreshold, lineError, mergeDistance;
};

struct EdgePass {
    FilterRegion region;
    float red, green, blue;
    uint32_t gray;
    float low, high;
    uint32_t fast, width, height, channel, channels;
};

struct BlurPass {
    float sigma;
    int32_t radius;
    uint32_t width, height;
    int32_t offset;
    uint32_t x, y, vertical, edge;
};

static void encodeLineTest(Fixture& f, LinePass pass, TextureRef input, TextureRef temp, TextureRef blurred,
                           TextureRef gradient, TextureRef map, BufferRef work, BufferRef endpoints, float sigma = 1.0f) {
    unsigned width = pass.width, height = pass.height;
    f.beginSequence();
    int radius = int(std::ceil(3.7 * sigma));
    f.run("blurImage", BlurPass{sigma, radius, width, height, 0, 0, 0, 0, 1}, width, height, {input, temp});
    f.run("blurImage", BlurPass{sigma, radius, width, height, 0, 0, 0, 1, 1}, width, height, {temp, blurred});
    EdgePass edge{{width, height, 0, 0, 0, 0, 1, 2}, 0, 0, 0, 0, 0, 0, 0, width, height, 0, 1};
    f.run("mpsSobel", edge, width, height, {blurred, gradient});
    f.run("mpsEDAnchors", pass, width, height, {gradient}, {work});
    f.run("mpsEDLines", pass, 1, 1, {gradient}, {work, endpoints});
    if (map) f.run("mpsEDEdgeMap", pass, map->width(), map->height(), {map}, {work});
    f.endSequence();
}

static void testLines(Fixture& f) {
    constexpr unsigned size = 128, capacity = 24, offset = 8;
    constexpr uint32_t marker = 0xa5a5a5a5;
    constexpr float tolerance = 5.0f;
    auto input = f.texture(size, size, PixelFormat::R32Float);
    auto temp = f.texture(size, size, PixelFormat::R32Float);
    auto blurred = f.texture(size, size, PixelFormat::R32Float);
    auto gradient = f.texture(size, size);
    auto map = f.texture(size, size, PixelFormat::R32Float);
    auto work = f.buffer(4 * size * size * sizeof(uint32_t));
    auto endpoints = f.buffer((offset + 2 * capacity + 2) * sizeof(uint32_t));
    auto* words = static_cast<uint32_t*>(endpoints->contents());
    using Point = std::array<float, 2>;
    using Segment = std::array<Point, 2>;
    auto generate = [&](const char* name, PixelFunction picture, std::vector<Segment> expected, unsigned limit) {
        fill(input, 1, picture);
        std::fill_n(words, offset + 2 * capacity + 2, marker);
        LinePass pass{size, size, 0, 0, 2, 14, limit, offset, 0.18f, 0.9f, 9.0f};
        encodeLineTest(f, pass, input, temp, blurred, gradient, map, work, endpoints);
        unsigned count = words[offset];
        if (count != std::min<unsigned>(expected.size(), limit)) {
            throw std::runtime_error(std::string(name) + " segment count " + std::to_string(count));
        }
        check(words[offset - 1] == marker && words[offset + 1 + 2 * limit] == marker, "EDLines output bounds");
        auto unpack = [](uint32_t xy) { return Point{float(xy & 65535u), float(xy >> 16u)}; };
        auto error = [](const Point& a, const Point& b) { return std::hypot(a[0] - b[0], a[1] - b[1]); };
        std::vector<bool> matched(expected.size());
        for (unsigned i = 0; i < count; ++i) {
            Point a = unpack(words[offset + 1 + i * 2]), b = unpack(words[offset + 2 + i * 2]);
            bool found = false;
            for (unsigned j = 0; j < expected.size(); ++j) {
                if (matched[j]) continue;
                const auto& segment = expected[j];
                if (std::min(std::max(error(a, segment[0]), error(b, segment[1])),
                             std::max(error(a, segment[1]), error(b, segment[0]))) <= tolerance) {
                    matched[j] = found = true;
                    break;
                }
            }
            if (!found) {
                throw std::runtime_error(std::string(name) + " unexpected segment (" + std::to_string(a[0]) + "," +
                    std::to_string(a[1]) + ") to (" + std::to_string(b[0]) + "," + std::to_string(b[1]) + ")");
            }
        }
        std::vector<float> pixels(size * size);
        map->getBytes(Region::make2D(0, 0, size, size), 0, 0, pixels.data(), size * sizeof(float), pixels.size() * sizeof(float));
        check(std::all_of(pixels.begin(), pixels.end(), [](float v) { return v == 0 || v == 1; }), "EDLines binary edge map");
        if (count) check(std::count(pixels.begin(), pixels.end(), 1.0f) >= 100, "EDLines edge map contains the traced line");
        if (!expected.size()) check(std::count(pixels.begin(), pixels.end(), 1.0f) == 0, "EDLines negative edge map");
    };
    Segment vertical{{Point{47.5f, 0}, Point{47.5f, 127}}};
    Segment horizontal{{Point{0, 55.5f}, Point{127, 55.5f}}};
    Segment diagonal{{Point{2, 0}, Point{127, 125}}};
    Segment reverse{{Point{0, 125}, Point{125, 0}}};
    generate("EDLines vertical", [](int x, int, int) { return x >= 48; }, {vertical}, capacity);
    generate("EDLines horizontal", [](int, int y, int) { return y >= 56; }, {horizontal}, capacity);
    generate("EDLines descending", [](int x, int y, int) { return std::clamp(0.5f + float(x - y - 2) * 0.7071068f, 0.0f, 1.0f); },
             {diagonal}, capacity);
    generate("EDLines ascending", [](int x, int y, int) { return std::clamp(0.5f + float(x + y - 125) * 0.7071068f, 0.0f, 1.0f); },
             {reverse}, capacity);
    Segment shallow{{Point{0, 30}, Point{127, 93.5f}}};
    generate("EDLines shallow", [](int x, int y, int) { return std::clamp(0.5f + float(y - 30 - 0.5f * x), 0.0f, 1.0f); },
             {shallow}, capacity);
    auto crossing = [](int x, int y, int) { return float((x >= 48) != (y >= 56)); };
    generate("EDLines crossing", crossing, {vertical, horizontal}, capacity);
    generate("EDLines capacity", crossing, {vertical, horizontal}, 1);
    generate("EDLines noise", [](int x, int y, int) {
        uint32_t value = uint32_t(y * size + x) * 747796405u + 2891336453u;
        uint32_t word = ((value >> ((value >> 28u) + 4u)) ^ value) * 277803737u;
        return float(((word >> 22u) ^ word) & 255u) * (0.25f / 255.0f);
    }, {}, capacity);
    generate("EDLines blank", [](int, int, int) { return 0.5f; }, {}, capacity);
    std::cout << "PASS EDLines angles, crossing, blank, noise, capacity and endpoints within " << tolerance << " pixels\n";
}

template<typename T>
static void testIntegerType(Fixture& f, PixelFormat format, const std::string& suffix) {
    auto src = f.texture(5, 3, format), dst = f.texture(5, 3, format);
    auto temp = f.texture(5, 3, format), arithmetic = f.texture(5, 3, format);
    const auto value = [](int x, int y, int) { return x + 1 + 3 * y - (std::is_signed_v<T> ? 3 : 0); };
    fill<T>(src, 1, value);
    struct PointPass { FilterRegion region; float threshold, maximum, red, green, blue; uint32_t gray; };
    PointPass point{{3, 3, 0, 0, 0, 0, 0, 5}, 0, 0, 0, 0, 0, 0};
    fill<T>(dst, 1, [](int, int, int) { return 0; });
    f.run("mpsFilterTranspose" + suffix, point, 3, 3, {src, dst});
    expect<T>(dst, 1, [=](int x, int y, int c) { return x < 3 ? value(y, x, c) : 0; }, "integer transpose");

    struct ArithmeticPass {
        float primary, secondary, bias, minimum, maximum;
        int32_t ax, ay, bx, by;
        uint32_t asx, asy, bsx, bsy, width, height, x, y, edgeA, edgeB, op;
    };
    ArithmeticPass binary{2.0f, 0.5f, 1.0f, -32, 32, 0, 0, 0, 0, 1, 1, 1, 1, 5, 3, 0, 0, 0, 0, 0};
    f.run("mpsArithmetic" + suffix, binary, 5, 3, {src, src, arithmetic});
    expect<T>(arithmetic, 1, [&](int x, int y, int c) { return T(2.5f * value(x, y, c) + 1); }, "integer arithmetic");

    struct ScanPass { FilterRegion region; float limit; uint32_t vertical; };
    ScanPass horizontal{{5, 3, 0, 0, 0, 0, 0, 0}, 0, 0}, vertical{horizontal};
    vertical.vertical = 1;
    auto integral = [=](int x, int y, int c) {
        int total = 0;
        for (int j = 0; j < y; ++j) {
            for (int i = 0; i < x; ++i) total += value(i, j, c);
        }
        return total;
    };
    f.beginSequence();
    f.run("mpsIntegral" + suffix, horizontal, 1, 3, {src, temp});
    f.run("mpsIntegral" + suffix, vertical, 5, 1, {temp, dst});
    f.endSequence();
    expect<T>(dst, 1, integral, "integer integral");
    auto floatTemp = f.texture(5, 3, PixelFormat::R32Float), floatResult = f.texture(5, 3, PixelFormat::R32Float);
    f.beginSequence();
    f.run("mpsIntegral" + suffix + "ToFloat", horizontal, 1, 3, {src, floatTemp});
    f.run("mpsFilterIntegral", vertical, 5, 1, {floatTemp, floatResult});
    f.endSequence();
    expect(floatResult, 1, integral, "integer to float integral");
}

#include "benchmark.inc"

int main(int argc, char** argv) {
    if (argc < 2 || argc > 3) {
        return 2;
    }
    Indium::init(nullptr, 0, false);
    int status = 0;
    try {
        auto device = createSystemDefaultDevice();
        check(bool(device), "no Indium device");
        DeviceEvents events(device);
        Fixture fixture(device, argv[1]);
        std::string mode = argc == 3 ? argv[2] : "";
        if (mode == "--benchmark") {
            benchmarkFilters(fixture);
        } else if (mode == "windows") {
            testWindows(fixture);
        } else if (mode == "reduce" || mode == "integral" || mode == "distance") {
            testReductions(fixture, mode);
        } else if (mode == "canny" || mode == "pyramid") {
            testEdgesAndPyramids(fixture, mode);
        } else if (mode == "normalized") {
            testHistogramAndKeypoints(fixture, true);
        } else if (mode.empty()) {
            testPointAndArithmetic(fixture);
            testWindows(fixture);
            testReductions(fixture);
            testExistingFilters(fixture);
            testEdgesAndPyramids(fixture);
            testHistogramAndKeypoints(fixture);
            testCopies(fixture);
            testLines(fixture);
            testIntegerType<int32_t>(fixture, PixelFormat::R32Sint, "Signed");
            testIntegerType<uint32_t>(fixture, PixelFormat::R32Uint, "Unsigned");
            fixture.checkCoverage();
        } else {
            throw std::invalid_argument("unknown test mode");
        }
    } catch (const std::exception& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        status = 1;
    }
    Indium::finit();
    return status;
}
