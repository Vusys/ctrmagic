/*
 * patch_binary.c - Patch Cut the Rope: Magic binary for iOS 6 compatibility
 *
 * Replaces LC_LOAD_DYLIB paths for frameworks that are missing or need
 * iOS 7+ symbol additions on iOS 6 with /usr/lib/iOS7Stubs.dylib.
 * Our stubs dylib re-exports UIKit/CoreTelephony so existing symbols
 * are still found, while adding missing iOS 7+ constants.
 *
 * Usage: patch_binary <path-to-ctrm-binary>
 *
 * Compile on-device:
 *   clang -arch armv7 -o patch_binary patch_binary.c
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/mman.h>

/* Mach-O structures - defined here to avoid header issues on iOS 6 */

#define MH_MAGIC      0xfeedface
#define FAT_MAGIC     0xbebafeca  /* NXSwapLong(0xcafebabe) - already swapped */
#define FAT_CIGAM     0xcafebabe
#define CPU_TYPE_ARM  12
#define CPU_SUBTYPE_ARM_V7  9
#define LC_LOAD_DYLIB 0xc

struct fat_header {
    uint32_t magic;
    uint32_t nfat_arch;
};

struct fat_arch {
    uint32_t cputype;      /* cpu_type_t */
    uint32_t cpusubtype;   /* cpu_subtype_t */
    uint32_t offset;
    uint32_t size;
    uint32_t align;
};

struct mach_header {
    uint32_t magic;
    uint32_t cputype;
    uint32_t cpusubtype;
    uint32_t filetype;
    uint32_t ncmds;
    uint32_t sizeofcmds;
    uint32_t flags;
};

struct load_command {
    uint32_t cmd;
    uint32_t cmdsize;
};

struct dylib {
    uint32_t name_offset;
    uint32_t timestamp;
    uint32_t current_version;
    uint32_t compat_version;
};

struct dylib_command {
    uint32_t cmd;
    uint32_t cmdsize;
    struct dylib dylib;
};

static uint32_t swap32(uint32_t v) {
    return ((v & 0xFF) << 24) |
           ((v & 0xFF00) << 8) |
           ((v & 0xFF0000) >> 8) |
           ((v & 0xFF000000) >> 24);
}

/* Frameworks to redirect through iOS7Stubs.dylib:
 * - Absent on iOS 6: StoreKit (not loadable), WebKit (added iOS 8)
 * - Present but missing iOS 7+ symbols: UIKit, CoreTelephony
 *   (our dylib re-exports these so existing symbols still resolve)
 * NOTE: Accounts, AdSupport, Social are in the iOS 6 dyld shared cache
 *       and must NOT be redirected (breaks ordinal binding). */
static const char *redirect_frameworks[] = {
    "StoreKit", "WebKit",
    "UIKit", "CoreTelephony"
};
#define NUM_REDIRECT (sizeof(redirect_frameworks) / sizeof(redirect_frameworks[0]))

static int is_redirect_framework(const char *path) {
    for (unsigned i = 0; i < NUM_REDIRECT; i++) {
        if (strstr(path, redirect_frameworks[i])) return 1;
    }
    return 0;
}

static int patch_missing_dylibs_in_slice(uint8_t *base, uint32_t slice_offset, uint32_t slice_size,
                                          const char *replacement) {
    struct mach_header *mh = (struct mach_header *)(base + slice_offset);

    if (mh->magic != MH_MAGIC) {
        fprintf(stderr, "Error: Bad Mach-O magic at offset %u\n", slice_offset);
        return -1;
    }

    printf("  Mach-O: %u load commands, %u bytes\n", mh->ncmds, mh->sizeofcmds);

    uint8_t *cmd_ptr = (uint8_t *)(mh + 1);
    int patched = 0;

    for (uint32_t i = 0; i < mh->ncmds; i++) {
        struct load_command *lc = (struct load_command *)cmd_ptr;

        if (lc->cmd == LC_LOAD_DYLIB) {
            struct dylib_command *dc = (struct dylib_command *)cmd_ptr;
            char *name = (char *)cmd_ptr + dc->dylib.name_offset;

            if (is_redirect_framework(name)) {
                printf("  Found: %s\n", name);

                /* Calculate available space for the new path */
                uint32_t name_space = dc->cmdsize - dc->dylib.name_offset;
                uint32_t new_len = strlen(replacement) + 1;

                if (new_len > name_space) {
                    fprintf(stderr, "Error: Replacement path too long (%u > %u)\n",
                            new_len, name_space);
                    return -1;
                }

                /* Zero out the old path and write the new one */
                memset(name, 0, name_space);
                memcpy(name, replacement, new_len);

                printf("  Patched -> %s\n", replacement);
                patched++;
            }
        }

        cmd_ptr += lc->cmdsize;
    }

    if (!patched) {
        fprintf(stderr, "Error: No redirect-framework LC_LOAD_DYLIB entries found\n");
        return -1;
    }

    printf("  Patched %d LC_LOAD_DYLIB entries\n", patched);
    return 0;
}

int main(int argc, char *argv[]) {
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <path-to-ctrm-binary> [replacement-path]\n", argv[0]);
        fprintf(stderr, "  replacement-path defaults to /usr/lib/iOS7Stubs.dylib\n");
        return 1;
    }

    const char *binary_path = argv[1];
    const char *replacement = argc > 2 ? argv[2] : "/usr/lib/iOS7Stubs.dylib";

    /* Open and mmap the binary */
    int fd = open(binary_path, O_RDWR);
    if (fd < 0) {
        perror("open");
        return 1;
    }

    struct stat st;
    if (fstat(fd, &st) < 0) {
        perror("fstat");
        close(fd);
        return 1;
    }

    uint8_t *data = mmap(NULL, st.st_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (data == MAP_FAILED) {
        perror("mmap");
        close(fd);
        return 1;
    }

    printf("Opened %s (%lld bytes)\n", binary_path, (long long)st.st_size);

    uint32_t magic = *(uint32_t *)data;
    int result = -1;

    if (magic == FAT_MAGIC) {
        /* FAT binary - big-endian header, find the armv7 slice */
        struct fat_header *fh = (struct fat_header *)data;
        uint32_t narch = swap32(fh->nfat_arch);
        struct fat_arch *archs = (struct fat_arch *)(data + sizeof(struct fat_header));

        printf("FAT binary with %u architectures\n", narch);

        for (uint32_t i = 0; i < narch; i++) {
            uint32_t cputype = swap32(archs[i].cputype);
            uint32_t cpusubtype = swap32(archs[i].cpusubtype);
            uint32_t offset = swap32(archs[i].offset);
            uint32_t size = swap32(archs[i].size);

            printf("  Arch %u: cputype=%u subtype=%u offset=%u size=%u\n",
                   i, cputype, cpusubtype, offset, size);

            if (cputype == CPU_TYPE_ARM && (cpusubtype & 0xFF) == CPU_SUBTYPE_ARM_V7) {
                printf("  -> armv7 slice found\n");
                result = patch_missing_dylibs_in_slice(data, offset, size, replacement);
                break;
            }
        }

        if (result == -1) {
            fprintf(stderr, "Error: armv7 slice not found in FAT binary\n");
        }
    } else if (magic == MH_MAGIC) {
        /* Thin Mach-O */
        printf("Thin Mach-O binary\n");
        result = patch_missing_dylibs_in_slice(data, 0, st.st_size, replacement);
    } else {
        fprintf(stderr, "Error: Unknown file format (magic: 0x%08x)\n", magic);
    }

    /* Sync and clean up */
    if (result == 0) {
        msync(data, st.st_size, MS_SYNC);
        printf("Binary patched successfully.\n");
    }

    munmap(data, st.st_size);
    close(fd);

    return result == 0 ? 0 : 1;
}
