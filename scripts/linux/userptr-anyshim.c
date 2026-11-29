/*
 * LD_PRELOAD shim: lets RADV import host memory that has a file behind it.
 *
 * Renderer port 1 (VICTORY_PORT_CONSTANTS) gives the card the title's own
 * memory through ID3D12Device13::OpenExistingHeapFromAddress1. vkd3d-proton
 * imports it with VK_EXT_external_memory_host; RADV goes through libdrm's
 * amdgpu_create_bo_from_user_mem, which always asks the kernel for
 * AMDGPU_GEM_USERPTR_ANONONLY. Wine's sections are memfd-backed
 * (server/mapping.c: memfd_create("wine-mapping")), so the kernel refuses
 * (EPERM from amdgpu_ttm_tt_get_user_pages) and vkd3d-proton quietly hands
 * out fresh memory instead: every world frame black.
 *
 * Clearing the flag lets the kernel pin the shared pages; they stay coherent
 * both ways (avatarmanz/VIctory-7900XTX#163, shim by jtrudeau1530, cause found
 * by Serph91P). Only DRM_IOCTL_AMDGPU_GEM_USERPTR is touched.
 *
 * Build: scripts/linux-userptr-shim.sh
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdarg.h>
#include <drm/drm.h>
#include <drm/amdgpu_drm.h>

static int (*real_ioctl)(int, unsigned long, ...);

int ioctl(int fd, unsigned long request, ...)
{
    va_list ap;
    va_start(ap, request);
    void *arg = va_arg(ap, void *);
    va_end(ap);
    if (!real_ioctl)
        real_ioctl = (int (*)(int, unsigned long, ...))dlsym(RTLD_NEXT, "ioctl");
    if (request == DRM_IOCTL_AMDGPU_GEM_USERPTR && arg)
        ((struct drm_amdgpu_gem_userptr *)arg)->flags &= ~AMDGPU_GEM_USERPTR_ANONONLY;
    return real_ioctl(fd, request, arg);
}
