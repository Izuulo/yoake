// LD_PRELOAD shim for the overview daemon (quickshell). Screencopy buffers allocated with explicit NVIDIA
// modifiers are rejected by Hyprland's toplevel export (NVIDIA 620.85, Hyprland 0.57), so every capture failed and
// the only way out was QS_DISABLE_DMABUF (slow CPU copies). Letting the driver pick the layout (implicit
// gbm_bo_create) works and keeps captures on the GPU. Built by tools/plugins-host-install, loaded by config/hypr/scripts/plugins-host.
#define _GNU_SOURCE
#include <stdint.h>
#include <gbm.h>

struct gbm_bo *gbm_bo_create_with_modifiers(struct gbm_device *d, uint32_t w, uint32_t h, uint32_t f,
                                            const uint64_t *mods, const unsigned int count) {
    (void)mods; (void)count;
    return gbm_bo_create(d, w, h, f, GBM_BO_USE_RENDERING);
}

struct gbm_bo *gbm_bo_create_with_modifiers2(struct gbm_device *d, uint32_t w, uint32_t h, uint32_t f,
                                             const uint64_t *mods, const unsigned int count, uint32_t flags) {
    (void)mods; (void)count; (void)flags;
    return gbm_bo_create(d, w, h, f, GBM_BO_USE_RENDERING);
}
