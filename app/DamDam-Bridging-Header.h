#ifndef BRIDGING_HEADER_H
#define BRIDGING_HEADER_H

#include "tinyasr.h"
#include "tinylid.h"
#include <dispatch/dispatch.h>
#include <sys/sysctl.h>

static inline void tinyhex_gcd_parallel_for(void *user, size_t n, tinyasr_task task, void *ctx) {
    (void)user;
    dispatch_apply_f(n, DISPATCH_APPLY_AUTO, ctx, task);
}

static inline uint32_t tinyhex_perf_core_count(void) {
    int count = 0;
    size_t size = sizeof(count);
    if (sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, NULL, 0) == 0 && count > 0) {
        return (uint32_t)count;
    }
    count = 0;
    size = sizeof(count);
    if (sysctlbyname("hw.physicalcpu", &count, &size, NULL, 0) == 0 && count > 0) {
        return (uint32_t)count;
    }
    return 4;
}

static inline void tinyhex_configure_gcd(tinyasr_models *m) {
    if (m != NULL) {
        uint32_t p = tinyhex_perf_core_count();
        if (p > 6) p = 6;
        tinyasr_set_parallel_for(m, tinyhex_gcd_parallel_for, NULL, p);
    }
}

#endif
