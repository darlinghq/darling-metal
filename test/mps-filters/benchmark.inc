// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

static void benchmarkFilters(Fixture& f) {
    constexpr unsigned size = 2048;
    constexpr size_t pixels = size_t(size) * size;
    const FilterRegion full{size, size, 0, 0, 0, 0, 1, 0};
    auto pixel = [](TextureRef texture, unsigned x, unsigned y) {
        float value = 0;
        texture->getBytes(Region::make2D(x, y, 1, 1), 0, 0, &value, sizeof(value), sizeof(value));
        return value;
    };
    auto timed = [&](const char* name, auto run) {
        auto start = std::chrono::steady_clock::now();
        f.beginSequence();
        run();
        f.endSequence();
        auto elapsed = std::chrono::duration<double>(std::chrono::steady_clock::now() - start);
        std::cout << name << ' ' << elapsed.count() << " s\n" << std::flush;
    };
    auto picture = [](int x, int y, int c) { return float((17 * x + 23 * y + 31 * c) % 251) / 250.0f; };
    auto src = f.texture(size, size), dst = f.texture(size, size), temp = f.texture(size, size);
    auto mono = f.texture(size, size, PixelFormat::R32Float);
    auto monoDst = f.texture(size, size, PixelFormat::R32Float);
    auto monoTemp = f.texture(size, size, PixelFormat::R32Float);
    fill(src, 4, picture);
    fill(mono, 1, picture);

    struct PointPass { FilterRegion region; float threshold, maximum, red, green, blue; uint32_t gray; };
    const char* pointNames[] = {"ThresholdBinary", "ThresholdBinaryInverse", "ThresholdToZero", "ThresholdToZeroInverse",
                                "ThresholdTruncate", "Transpose"};
    for (unsigned kind = 0; kind < 6; ++kind) {
        PointPass pass{full, 0.3f, 1.0f, 0.299f, 0.587f, 0.114f, 1};
        pass.region.kind = kind;
        timed(pointNames[kind], [&] { f.run("mpsFilterPoint", pass, size, size, {src, dst}); });
    }

    struct ArithmeticPass {
        float primary, secondary, bias, minimum, maximum;
        int32_t ax, ay, bx, by;
        uint32_t asx, asy, bsx, bsy, width, height, x, y, edgeA, edgeB, op;
    };
    auto other = f.texture(size, size);
    fill(other, 4, [](int x, int y, int c) { return 1.0f + float((x + y + c) % 11); });
    const char* arithmeticNames[] = {"Add", "Subtract", "Multiply", "Divide"};
    for (unsigned kind = 0; kind < 4; ++kind) {
        ArithmeticPass pass{2, 0.5f, 0.1f, -10, 10, 0, 0, 0, 0, 1, 1, 1, 1, size, size, 0, 0, 0, 0, kind};
        timed(arithmeticNames[kind], [&] { f.run("addImages", pass, size, size, {src, other, dst}); });
    }

    struct WindowPass { FilterRegion region; uint32_t width, height; float bias; };
    struct SeparablePass { int32_t size; uint32_t kind; int32_t offset; uint32_t width, height, x, y, vertical, edge; };
    auto weights = f.buffer(9 * sizeof(float));
    const std::array<float, 9> taps{0, 1, 0, 1, -4, 1, 0, 1, 0};
    std::copy(taps.begin(), taps.end(), static_cast<float*>(weights->contents()));
    const char* windowNames[] = {"Convolution", "Dilate", "Erode", "Median", "Laplacian"};
    auto r8 = f.texture(size, size, PixelFormat::R8Unorm), r8Out = f.texture(size, size, PixelFormat::R8Unorm);
    fill<uint8_t>(r8, 1, [&](int x, int y, int c) { return picture(x, y, c) * 255; });
    for (unsigned kind = 0; kind < 5; ++kind) {
        WindowPass pass{full, 3, 3, 0};
        pass.region.kind = kind == 4 ? 0 : kind;
        timed(windowNames[kind], [&] {
            if (kind == 3) f.run("mpsFilterMedian", pass, size, size, {r8, r8Out});
            else f.run("mpsFilterWindow", pass, size, size, {src, dst}, {weights});
        });
        if (kind == 3) {
            for (int coordinate : {0, 13, 1024, 2047}) {
                uint8_t actual = 0;
                r8Out->getBytes(Region::make2D(coordinate, coordinate, 1, 1), 0, 0, &actual, 1, 1);
                std::array<uint8_t, 9> expected{};
                for (int i = 0; i < 9; ++i) {
                    int x = std::clamp(coordinate + i % 3 - 1, 0, 2047);
                    int y = std::clamp(coordinate + i / 3 - 1, 0, 2047);
                    expected[i] = uint8_t(picture(x, y, 0) * 255);
                }
                std::sort(expected.begin(), expected.end());
                check(actual == expected[4], "large-image median reference");
            }
        }
    }
    const char* separableNames[] = {"Box", "Tent", "AreaMax", "AreaMin"};
    for (unsigned kind = 0; kind < 4; ++kind) {
        timed(separableNames[kind], [&] {
            f.run("filterWindow", SeparablePass{5, kind, 0, size, size, 0, 0, 0, 1}, size, size, {src, temp});
            f.run("filterWindow", SeparablePass{5, kind, 0, size, size, 0, 0, 1, 1}, size, size, {temp, dst});
        });
    }
    timed("GaussianBlur", [&] {
        f.run("blurImage", BlurPass{1.414214f, 6, size, size, 0, 0, 0, 0, 1}, size, size, {src, temp});
        f.run("blurImage", BlurPass{1.414214f, 6, size, size, 0, 0, 0, 1, 1}, size, size, {temp, dst});
    });

    struct ScalePass { float origin, inverseScale, filterWidth; uint32_t width, height, x, y, vertical, lanczos, edge; };
    for (unsigned lanczos : {0, 1}) {
        timed(lanczos ? "LanczosScale" : "BilinearScale", [&] {
            f.run("scaleImage", ScalePass{0.25f, 1, 1, size, size, 0, 0, 0, lanczos, 1}, size, size, {src, temp});
            f.run("scaleImage", ScalePass{0.25f, 1, 1, size, size, 0, 0, 1, lanczos, 1}, size, size, {temp, dst});
        });
    }

    struct ConvertPass { float r, g, b; int32_t dx, dy; uint32_t width, height, x, y, srcAlpha, destAlpha, edge; };
    timed("Conversion", [&] {
        f.run("convertImage", ConvertPass{0, 0, 0, 0, 0, size, size, 0, 0, 0, 1, 0}, size, size, {src, dst});
    });
    struct GuidedPass { int32_t before, after; uint32_t combined, gray, weighted; float epsilon, scale, offset; };
    GuidedPass guided{1, 1, 1, 0, 0, 0.001f, 1, 0};
    timed("GuidedFilter", [&] {
        f.run("guidedRegress", guided, size, size, {mono, src, mono, dst, other});
        f.run("guidedAverage", guided, size, size, {dst, temp});
        f.run("guidedReconstruct", guided, size, size, {src, temp, other, monoDst});
    });

    struct ReducePass { FilterRegion region; int32_t x, y; uint32_t width, height; };
    const char* reductionNames[] = {"ReduceColumnMax", "ReduceColumnMean", "ReduceColumnMin", "ReduceColumnSum",
                                     "ReduceRowMax", "ReduceRowMean", "ReduceRowMin", "ReduceRowSum",
                                     "StatisticsMean", "StatisticsMeanAndVariance", "StatisticsMinAndMax"};
    for (unsigned kind = 0; kind < 11; ++kind) {
        unsigned width = kind < 4 ? size : kind < 9 ? 1 : 2;
        unsigned height = kind >= 4 && kind < 8 ? size : 1;
        auto output = f.texture(width, height);
        ReducePass pass{{width, height, 0, 0, 0, 0, 0, kind}, 0, 0, size, size};
        timed(reductionNames[kind], [&] { f.run("mpsFilterReduce", pass, width, height, {src, output}); });
    }

    struct ScanPass { FilterRegion region; float limit; uint32_t vertical; };
    for (unsigned squared : {0, 1}) {
        ScanPass horizontal{full, 0, 0}, vertical{full, 0, 1};
        horizontal.region.kind = squared;
        timed(squared ? "IntegralOfSquares" : "Integral", [&] {
            f.run("mpsFilterIntegral", horizontal, 1, size, {mono, monoTemp});
            f.run("mpsFilterIntegral", vertical, size, 1, {monoTemp, monoDst});
        });
        for (int coordinate : {0, 39, 1025, 2047}) {
            double expected = 0;
            for (int y = 0; y < coordinate; ++y) {
                for (int x = 0; x < coordinate; ++x) {
                    double value = picture(x, y, 0);
                    expected += squared ? value * value : value;
                }
            }
            near(pixel(monoDst, coordinate, coordinate), float(expected), "large-image integral reference",
                 std::max(0.001f, 0.00001f * float(expected)));
        }
    }
    struct DistancePass { FilterRegion region; float limit; uint32_t width, height, channels; };
    DistancePass distance{full, 20, size, size, 1};
    fill(mono, 1, [](int x, int y, int) { return x % 71 == 0 && y % 113 == 0; });
    {
        auto rows = f.buffer(pixels * sizeof(Pixel)), envelope = f.buffer(pixels * 2 * sizeof(uint32_t));
        timed("EuclideanDistanceTransform", [&] {
            f.run("mpsDistanceRows", distance, size, 1, {mono}, {rows});
            f.run("mpsDistanceColumns", distance, size, 1, {monoDst}, {rows, envelope});
        });
        for (unsigned x : {0u, 13u, 70u, 1027u, 2047u}) {
            for (unsigned y : {0u, 6u, 119u, 1029u, 2047u}) {
                int dx = std::abs(int(x) - 71 * std::min(int((x + 35) / 71), 2047 / 71));
                int dy = std::abs(int(y) - 113 * std::min(int((y + 56) / 113), 2047 / 113));
                float expected = std::hypot(float(dx), float(dy));
                near(pixel(monoDst, x, y), expected > distance.limit ? INFINITY : expected,
                     "large-image Euclidean distance reference");
            }
        }
    }

    EdgePass edge{full, 0.299f, 0.587f, 0.114f, 1, 0.2f, 0.4f, 1, size, size, 0, 1};
    timed("Sobel", [&] { f.run("mpsSobel", edge, size, size, {src, monoDst}); });
    {
        auto labels = f.buffer(pixels * 2 * sizeof(uint32_t));
        edge.region.kind = 1;
        auto canny = [&] {
            f.run("blurImage", BlurPass{1.414214f, 6, size, size, 0, 0, 0, 0, 1}, size, size, {src, temp});
            f.run("blurImage", BlurPass{1.414214f, 6, size, size, 0, 0, 0, 1, 1}, size, size, {temp, dst});
            f.run("mpsSobel", edge, size, size, {dst, temp});
            f.run("mpsCannySuppress", edge, size, size, {temp}, {labels});
            if (!edge.fast) f.run("mpsCannyTrace", edge, 1, 1, {}, {labels});
            f.run("mpsCannyOutput", edge, size, size, {monoDst}, {labels});
        };
        timed("Canny fast", canny);
        edge.fast = 0;
        timed("Canny full", canny);
    }
    {
        fill(mono, 1, [](int x, int y, int) { return (x >= 1100) != (y >= 890); });
        auto work = f.buffer(4 * pixels * sizeof(uint32_t));
        auto endpoints = f.buffer((1 + 2 * 256) * sizeof(uint32_t));
        LinePass pass{size, size, 0, 0, 32, 32, 256, 0, 0.2f, 0.05f, 0.0025f * std::hypot(float(size), float(size))};
        auto start = std::chrono::steady_clock::now();
        encodeLineTest(f, pass, mono, monoTemp, monoDst, temp, r8Out, work, endpoints, 2.0f);
        auto elapsed = std::chrono::duration<double>(std::chrono::steady_clock::now() - start);
        std::cout << "EDLines " << elapsed.count() << " s\n" << std::flush;
    }

    struct alignas(16) HistPass {
        Pixel low, high, threshold;
        uint32_t bins, channels, first, second, x, y, width, height, normalized, alphaOnly;
    };
    struct alignas(16) ApplyPass { Pixel low, high; FilterRegion region; uint32_t bins, channels, alphaOnly; };
    HistPass hist{{0, 0, 0, 0}, {1, 1, 1, 1}, {0, 0, 0, 0}, 256, 4, 0, 0, 0, 0, size, size, 0, 0};
    auto histogram = f.buffer(4 * 256 * sizeof(uint32_t));
    auto table = f.buffer(4 * 256 * sizeof(float));
    auto desired = f.buffer(4 * 256 * sizeof(uint32_t));
    std::fill_n(static_cast<uint32_t*>(desired->contents()), 4 * 256, 1);
    auto range = f.texture(2, 1), limits = f.texture(2, 1);
    auto partial = f.buffer((size / 64) * size * 2 * sizeof(Pixel));
    timed("Histogram", [&] {
        f.run("mpsHistogramClear", hist, 256, 4, {}, {histogram});
        f.run("mpsHistogramCount", hist, size, size, {src, src}, {histogram});
    });
    hist.normalized = 1;
    timed("NormalizedHistogram", [&] {
        f.run("mpsHistogramClear", hist, 256, 4, {}, {histogram});
        f.run("mpsHistogramRangeTiles", hist, size / 64, size, {src}, {partial});
        f.run("mpsHistogramRange", hist, 1, 1, {range, limits}, {partial});
        f.run("mpsHistogramCount", hist, size, size, {src, limits}, {histogram});
    });
    for (unsigned specification : {0, 1}) {
        hist.normalized = specification;
        timed(specification ? "HistogramSpecification" : "HistogramEqualization", [&] {
            f.run("mpsHistogramCDF", hist, 256, 4, {}, {histogram, desired, table});
            f.run("mpsHistogramApply", ApplyPass{hist.low, hist.high, full, 256, 4, 0}, size, size, {src, dst}, {table});
        });
    }
    struct KeypointPass { uint32_t regions, capacity, countOffset, dataOffset; float minimum; };
    auto regions = f.buffer(4 * sizeof(uint32_t)), points = f.buffer(512 * sizeof(uint32_t));
    const uint32_t rectangle[] = {0, 0, size, size};
    std::copy(std::begin(rectangle), std::end(rectangle), static_cast<uint32_t*>(regions->contents()));
    timed("FindKeypoints", [&] {
        f.run("mpsFindKeypoints", KeypointPass{1, 256, 0, 0, 0.5f}, 1, 1, {r8}, {regions, histogram, points});
    });
    check(*static_cast<uint32_t*>(histogram->contents()) == 256, "large-image keypoint capacity");
    near(static_cast<float*>(points->contents())[511], 1.0f, "large-image keypoint strength");

    struct CopyPass { uint32_t width, height, channels, firstChannel, slice, base, planar, type; };
    {
        auto matrix = f.buffer(pixels * 4 * sizeof(float));
        CopyPass pass{size, size, 4, 0, 0, 0, 1, 0x10000020};
        timed("ImageCopyToMatrix", [&] { f.run("mpsCopyToMatrix", pass, size, size, {src}, {matrix}); });
        timed("MatrixCopyToImage", [&] { f.run("mpsCopyToImage", pass, size, size, {dst}, {matrix}); });
    }

    struct PyramidPass { FilterRegion region; int32_t width, height; float bias, scale; };
    const float taps1D[] = {0.0625f, 0.25f, 0.375f, 0.25f, 0.0625f};
    auto pyramidWeights = f.buffer(25 * sizeof(float));
    auto* taps2D = static_cast<float*>(pyramidWeights->contents());
    for (unsigned y = 0; y < 5; ++y) {
        for (unsigned x = 0; x < 5; ++x) taps2D[y * 5 + x] = taps1D[x] * taps1D[y];
    }
    auto gaussian = f.texture(size, size, PixelFormat::R32Float, 1, true);
    auto detail = f.texture(size, size, PixelFormat::R32Float, 1, true);
    auto reconstruction = f.texture(size, size, PixelFormat::R32Float, 1, true);
    auto views = [](TextureRef texture) {
        std::vector<TextureRef> levels;
        for (size_t i = 0; i < texture->mipmapLevelCount(); ++i) {
            levels.push_back(texture->newTextureView(texture->pixelFormat(), TextureType::e2D, {i, 1}, {0, 1}));
        }
        return levels;
    };
    auto g = views(gaussian), d = views(detail), r = views(reconstruction);
    f.run("mpsPyramidCopy", PyramidPass{full, 5, 5, 0, 1}, size, size, {mono, g[0]});
    timed("GaussianPyramid", [&] {
        for (size_t i = 1; i < g.size(); ++i) {
            unsigned width = g[i]->width(), height = g[i]->height();
            f.run("reducePyramid", PyramidPass{{width, height, 0, 0, 0, 0, 1, 0}, 5, 5, 0, 1},
                  width, height, {g[i - 1], g[i]}, {pyramidWeights});
        }
    });
    timed("LaplacianPyramidSubtract", [&] {
        for (size_t i = 0; i + 1 < g.size(); ++i) {
            unsigned width = g[i]->width(), height = g[i]->height();
            f.run("mpsPyramidCombine", PyramidPass{{width, height, 0, 0, 0, 0, 1, 1}, 5, 5, 0, 1},
                  width, height, {g[i], g[i + 1], d[i]}, {pyramidWeights});
        }
    });
    timed("LaplacianPyramidAdd", [&] {
        for (size_t i = g.size() - 1; i-- > 0;) {
            unsigned width = g[i]->width(), height = g[i]->height();
            auto coarse = i + 2 == g.size() ? g.back() : r[i + 1];
            f.run("mpsPyramidCombine", PyramidPass{{width, height, 0, 0, 0, 0, 1, 2}, 5, 5, 0, 1},
                  width, height, {d[i], coarse, r[i]}, {pyramidWeights});
        }
    });
}
