#ifndef MOTIONACCESS_TESTS_MINI_TEST_H
#define MOTIONACCESS_TESTS_MINI_TEST_H

// Arnes minimo de pruebas (sin dependencias) para compilar en el PC con cualquier g++.

#include <cmath>
#include <cstdio>
#include <cstdlib>

static int g_checks = 0;
static int g_failures = 0;

#define CHECK(cond)                                                                  \
    do {                                                                             \
        ++g_checks;                                                                  \
        if (!(cond)) {                                                               \
            ++g_failures;                                                            \
            std::printf("  FALLO %s:%d: %s\n", __FILE__, __LINE__, #cond);           \
        }                                                                            \
    } while (0)

#define CHECK_NEAR(a, b, tol)                                                                          \
    do {                                                                                               \
        ++g_checks;                                                                                    \
        const double va_ = static_cast<double>(a), vb_ = static_cast<double>(b);                        \
        if (!(std::fabs(va_ - vb_) <= static_cast<double>(tol))) {                                     \
            ++g_failures;                                                                              \
            std::printf("  FALLO %s:%d: %s=%g esperado %s=%g (tol %g)\n", __FILE__, __LINE__, #a, va_, \
                        #b, vb_, static_cast<double>(tol));                                            \
        }                                                                                              \
    } while (0)

#define RUN(test)                                                         \
    do {                                                                  \
        const int before_ = g_failures;                                   \
        test();                                                           \
        std::printf("%s %s\n", g_failures == before_ ? "ok   " : "FALLA", #test); \
    } while (0)

#define TEST_MAIN_END()                                                                     \
    std::printf("%d comprobaciones, %d fallos\n", g_checks, g_failures);                    \
    return g_failures == 0 ? 0 : 1

#endif  // MOTIONACCESS_TESTS_MINI_TEST_H
