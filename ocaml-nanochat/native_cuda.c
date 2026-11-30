#include <dlfcn.h>
#include <caml/alloc.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

static void *driver;

static void *cuda_symbol(const char *name) {
    if (!driver) {
        driver = dlopen("libcuda.so.1", RTLD_LAZY | RTLD_LOCAL);
        if (!driver) caml_failwith("Could not open the CUDA driver");
    }
    void *symbol = dlsym(driver, name);
    if (!symbol) caml_failwith(name);
    return symbol;
}

CAMLprim value nanochat_cuda_info(value unit) {
    CAMLparam1(unit);
    CAMLlocal2(result, name);
    int (*get_device_name)(char *, int, int) = cuda_symbol("cuDeviceGetName");
    int (*get_capability)(int *, int *, int) = cuda_symbol("cuDeviceComputeCapability");
    char buffer[256];
    int major, minor;
    if (get_device_name(buffer, sizeof buffer, 0) || get_capability(&major, &minor, 0))
        caml_failwith("Could not query the first CUDA device");
    name = caml_copy_string(buffer);
    result = caml_alloc_tuple(2);
    Store_field(result, 0, name);
    Store_field(result, 1, Val_int(major));
    CAMLreturn(result);
}

CAMLprim value nanochat_cuda_synchronize(value unit) {
    static int (*synchronize)(void);
    if (!synchronize) synchronize = cuda_symbol("cuCtxSynchronize");
    if (synchronize()) caml_failwith("CUDA synchronization failed");
    return Val_unit;
}

CAMLprim value nanochat_cuda_memory_is_low(value unit) {
    static int (*read_memory)(size_t *, size_t *);
    if (!read_memory) read_memory = cuda_symbol("cuMemGetInfo_v2");
    size_t free_bytes, total_bytes;
    if (read_memory(&free_bytes, &total_bytes)) caml_failwith("Could not query CUDA memory");
    return Val_bool(free_bytes < total_bytes / 4);
}
