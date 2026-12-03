#include <libproc.h>
#include <stdint.h>
#include <sys/resource.h>

int worker_memory(int pid, uint64_t *current, uint64_t *peak) {
    struct rusage_info_v4 info = {0};
    if (proc_pid_rusage(pid, RUSAGE_INFO_V4, (rusage_info_t *)&info) != 0) return -1;
    *current = info.ri_phys_footprint;
    *peak = info.ri_lifetime_max_phys_footprint;
    return 0;
}
