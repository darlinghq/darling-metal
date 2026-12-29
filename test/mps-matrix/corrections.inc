// Copyright (C) 2026 Lubos Dolezel
// SPDX-FileCopyrightText: 2026 Lubos Dolezel
// SPDX-License-Identifier: MPL-2.0

static unsigned correctionChecks(Context& ctx) {
    unsigned failures = 0;
    auto run = [&](const char* name, auto test) {
        try {
            test();
            std::cout << "PASS " << name << '\n';
        } catch (const std::exception& e) {
            ++failures;
            std::cerr << "FAIL " << name << " (" << e.what() << ")\n";
        }
    };
    Plane<float> input(ctx, 1, 2), incoming(ctx, 1, 2), output(ctx, 1, 2), dx(ctx, 1, 2);
    auto activation = [&](uint32_t neuron, float a, float b, float c, float x, float other) {
        input.at(1, 0, 0) = x;
        input.at(1, 0, 1) = other;
        incoming.at(1, 0, 0) = incoming.at(1, 0, 1) = 1;
        MPSMatrixPass p{};
        p.rows = 1; p.columns = 2; p.alpha = 1; p.neuron = neuron; p.a = a; p.b = b; p.c = c;
        ctx.run("activation", p, {input.bind(), {}, output.bind(), {}, {}, {}, {}, {}, {}}, 2);
        p.flags = 1;
        ctx.run("activation", p, {input.bind(), incoming.bind(), dx.bind(), {}, {}, {}, {}, {}, {}}, 2);
    };
    for (float base : {3.0f, -1.0f}) {
        const double actualBase = base == -1 ? std::exp(1.0) : base;
        const double e = std::pow(actualBase, 2);
        run(base == -1 ? "exponential base e" : "exponential base 3", [&] {
            activation(13, 2, 1, base, 0.5f, 0.5f);
            near(output.at(1, 0, 0), e, "forward");
        });
        run(base == -1 ? "exponential gradient base e" : "exponential gradient base 3", [&] {
            near(dx.at(1, 0, 0), 2 * std::log(actualBase) * e, "derivative");
        });
        run(base == -1 ? "logarithm base e" : "logarithm base 3", [&] {
            activation(14, 2, 1, base, 0.5f, 0.5f);
            near(output.at(1, 0, 0), std::log(2.0) / std::log(actualBase), "forward");
        });
        run(base == -1 ? "logarithm gradient base e" : "logarithm gradient base 3", [&] {
            near(dx.at(1, 0, 0), 1 / std::log(actualBase), "derivative");
        });
    }
    run("ReLU gradient at zero", [&] {
        activation(1, 0.25f, 0, 0, 0, 0);
        near(dx.at(1, 0, 0), 0.25, "derivative");
    });
    run("PReLU gradient at zero", [&] {
        activation(10, 0.25f, 0, 0, 0, 0);
        near(dx.at(1, 0, 0), 0.25, "derivative");
    });
    run("HardSigmoid gradient at the lower bound", [&] {
        activation(4, 2, 0, 0, 0, 0.5f);
        near(dx.at(1, 0, 0), 2, "lower derivative");
    });
    run("HardSigmoid gradient at the upper bound", [&] {
        near(dx.at(1, 0, 1), 2, "upper derivative");
    });
    run("ReLUN gradient at the cap", [&] {
        activation(11, 0.25f, 2, 0, 2, 3);
        near(dx.at(1, 0, 0), 0, "cap derivative");
        near(dx.at(1, 0, 1), 0, "above cap");
    });
    for (bool lower : {false, true}) {
        Plane<float> a(ctx, 3, 3), result(ctx, 3, 3);
        Plane<int32_t> status(ctx, 1, 1);
        a.at(1, 0, 0) = 4;
        a.at(1, lower ? 1 : 0, lower ? 0 : 1) = 2;
        a.at(1, 1, 1) = 0;
        MPSMatrixPass p{};
        p.rows = p.columns = 3; p.flags = lower ? 11 : 9;
        ctx.run("factor", p, {a.bind(), result.bind(), {}, status.bind(), workspace(ctx, 9)}, 1);
        run(lower ? "failed lower Cholesky writes partial factor" : "failed upper Cholesky writes partial factor", [&] {
            check(status.at(1, 0, 0) == -3, "status");
            near(result.at(1, 0, 0), 2, "first pivot");
            near(result.at(1, lower ? 1 : 0, lower ? 0 : 1), 1, "factor before failed pivot");
        });
        run(lower ? "lower Cholesky writes the failed pivot" : "upper Cholesky writes the failed pivot", [&] {
            near(result.at(1, 1, 1), -1, "failed pivot");
            near(result.at(1, 2, 2), result.sentinel, "unprocessed pivot");
        });
    }
    run("copy transposes then permutes destination axes", [&] {
        Plane<float> a(ctx, 4, 5), result(ctx, 5, 6);
        Plane<uint32_t> rows(ctx, 1, 3), columns(ctx, 1, 3);
        const uint32_t dstRows[] = {2, 0, 1}, dstColumns[] = {1, 0};
        for (uint32_t r = 0; r < 3; ++r) rows.at(1, 0, r) = dstRows[r];
        for (uint32_t c = 0; c < 2; ++c) columns.at(1, 0, c) = dstColumns[c];
        columns.at(1, 0, 2) = 2;
        for (uint32_t r = 0; r < 2; ++r) {
            for (uint32_t c = 0; c < 3; ++c) a.at(1, r + 1, c + 2) = 10 * r + c;
        }
        MPSMatrixPass p{};
        p.rows = 2; p.columns = 3; p.interior = 4; p.index = 5; p.flags = 2;
        p.layout[6] = {1, 2}; p.layout[7] = {1, 2}; p.layout[8] = {5, 6};
        ctx.run("copy", p, {a.bind(), result.bind(), {}, rows.bind(), columns.bind(), workspace(ctx, 6)}, 1);
        for (uint32_t r = 0; r < 2; ++r) {
            for (uint32_t c = 0; c < 3; ++c) {
                near(result.at(1, dstRows[c] + 1, dstColumns[r] + 2), 10 * r + c, "destination permutation");
            }
        }
        near(result.at(1, 0, 1), result.sentinel, "destination outside the copy");
    });
    run("default Float32 preserves Philox bits", [&] {
        MPSMatrixPass p{};
        p.rows = 1; p.columns = 2; p.flags = 1;
        ctx.run("philox", p, {output.bind(), {}}, 2);
        uint32_t bits;
        std::memcpy(&bits, &output.at(1, 0, 0), sizeof(bits));
        check(bits == 0x6627e8d5u, "Random123 zero counter and key");
    });
    run("uniform excludes an adjacent Float32 upper endpoint", [&] {
        Plane<float> values(ctx, 1, 32);
        MPSMatrixPass p{};
        p.rows = 1; p.columns = 32; p.flags = 2;
        p.a = 1; p.b = std::nextafter(1.0f, 2.0f);
        ctx.run("philox", p, {values.bind(), {}}, 32);
        for (uint32_t c = 0; c < 32; ++c) check(values.at(1, 0, c) == 1, "upper endpoint");
    });
    return failures;
}
