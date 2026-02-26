/*
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 Vusys
 *
 * patch_binary.c - Standalone Mach-O binary patcher for Cut the Rope: Magic (CTRM)
 *
 * PURPOSE:
 *   CTRM requires iOS 7+ and links against frameworks that either don't exist
 *   on iOS 6 or are present but missing iOS 7+ symbols. When dyld tries to load
 *   these at launch, the app crashes before any application code runs. This tool
 *   rewrites LC_LOAD_DYLIB entries in the app's Mach-O binary so those framework
 *   references point to /usr/lib/iOS7Stubs.dylib instead, which provides the
 *   missing symbols and re-exports the real frameworks where needed.
 *
 * FRAMEWORKS REDIRECTED AND WHY:
 *   - StoreKit:       The dylib is not loadable on iOS 6 (missing from shared cache
 *                      in a usable form). Crashes dyld at launch.
 *   - WebKit:          Was not added until iOS 8. Does not exist at all on iOS 6.
 *   - UIKit:           EXISTS on iOS 6, but missing iOS 7+ symbol exports like
 *                      UIActivityTypeAddToReadingList. CTRM v1.2.0+ references
 *                      these and crashes with "symbol not found". Our stubs dylib
 *                      uses LC_REEXPORT_DYLIB to re-export the real UIKit so ALL
 *                      existing symbols still resolve, then adds the missing ones.
 *   - CoreTelephony:   Same situation as UIKit — exists on iOS 6 but missing iOS 7+
 *                      constants like CTRadioAccessTechnologyLTE. Re-exported the
 *                      same way.
 *
 * FRAMEWORKS INTENTIONALLY NOT REDIRECTED:
 *   Accounts, AdSupport, and Social are present in the iOS 6 dyld shared cache
 *   and work fine as-is. An earlier version redirected them too, but this broke
 *   two-level namespace ordinal symbol binding, causing a crash in
 *   -[BCOVCuePoint compare:] at launch on CTRM v1.4.2. (Fixed in commit b616ab2.)
 *
 * FAT VS THIN BINARIES:
 *   CTRM v1.0.0 ships as a FAT (universal) binary with armv7 + armv6 slices.
 *   v1.1.0 through v1.8.1 are thin armv7 binaries. v1.9.0+ are arm64-only and
 *   cannot be patched (iOS 6.1.3 on iPad 2/4 is armv7). This tool handles both
 *   FAT and thin formats and targets only the armv7 slice.
 *
 * RELATIONSHIP TO THE SPRINGBOARD HOOK:
 *   This standalone tool was the original manual patching approach. It was later
 *   superseded by an embedded patcher in iOS7Stubs.m that runs automatically via
 *   a SpringBoard hook when the user taps the app icon. Both implementations are
 *   functionally identical — this tool remains useful for manual testing, debugging,
 *   and understanding the patching logic in isolation.
 *
 * Usage: patch_binary <path-to-ctrm-binary> [replacement-dylib-path]
 *
 * Compile on-device (jailbroken iOS):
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

/*
 * Mach-O structure definitions.
 *
 * We define these manually rather than #including <mach-o/loader.h> and
 * <mach-o/fat.h> because the system headers on jailbroken iOS 6 may be
 * incomplete or absent (no SDK installed). These definitions are the minimal
 * subset needed for our load-command rewriting.
 */

/* 0xfeedface: magic number for a 32-bit Mach-O file (armv7 is 32-bit). */
#define MH_MAGIC      0xfeedface

/*
 * FAT_MAGIC is 0xbebafeca — the LITTLE-ENDIAN in-memory representation of
 * the canonical FAT magic value 0xcafebabe. FAT headers are stored in
 * big-endian (network) byte order on disk, but when we read the first 4 bytes
 * into a uint32_t on a little-endian ARM CPU, the bytes get reversed.
 *
 * An earlier version of this tool compared against 0xcafebabe directly, which
 * is how the value appears in documentation and hex editors. That comparison
 * always failed on the little-endian ARM CPU because the in-memory uint32_t
 * read as 0xbebafeca. This was fixed in commit dcae8ce.
 *
 * We also define FAT_CIGAM (0xcafebabe) for completeness — it would match if
 * the CPU were big-endian, but iOS devices are always little-endian.
 */
#define FAT_MAGIC     0xbebafeca
#define FAT_CIGAM     0xcafebabe

#define CPU_TYPE_ARM  12          /* Mach-O constant for ARM architecture */
#define CPU_SUBTYPE_ARM_V7  9     /* armv7 subtype — what iOS 6.1.3 iPad 2/4 uses */
#define LC_LOAD_DYLIB 0xc        /* Load command type for dynamically linked libraries */

/* FAT (universal) binary header — sits at the very start of the file.
 * All fields are big-endian and must be byte-swapped on ARM. */
struct fat_header {
    uint32_t magic;        /* FAT_MAGIC (0xbebafeca on LE) or FAT_CIGAM */
    uint32_t nfat_arch;    /* Number of architecture slices in the file */
};

/* Describes one architecture slice within a FAT binary.
 * Immediately follows the fat_header, repeated nfat_arch times.
 * All fields are big-endian. */
struct fat_arch {
    uint32_t cputype;      /* CPU type (e.g., CPU_TYPE_ARM = 12) */
    uint32_t cpusubtype;   /* CPU subtype (e.g., CPU_SUBTYPE_ARM_V7 = 9) */
    uint32_t offset;       /* Byte offset of this slice within the file */
    uint32_t size;         /* Size of this slice in bytes */
    uint32_t align;        /* Alignment as a power of 2 */
};

/* 32-bit Mach-O header — sits at the start of a thin binary or at the
 * start of each slice within a FAT binary. Native byte order. */
struct mach_header {
    uint32_t magic;        /* MH_MAGIC (0xfeedface) for 32-bit */
    uint32_t cputype;
    uint32_t cpusubtype;
    uint32_t filetype;     /* MH_EXECUTE for an app binary */
    uint32_t ncmds;        /* Number of load commands following this header */
    uint32_t sizeofcmds;   /* Total size in bytes of all load commands */
    uint32_t flags;
};

/* Generic load command header. Every load command starts with these two
 * fields, which let us iterate through the command list even if we don't
 * understand a particular command type. */
struct load_command {
    uint32_t cmd;          /* Command type (e.g., LC_LOAD_DYLIB) */
    uint32_t cmdsize;      /* Total size of this command including the header */
};

/* The dylib descriptor embedded within an LC_LOAD_DYLIB command.
 * name_offset is relative to the start of the dylib_command, not the file. */
struct dylib {
    uint32_t name_offset;      /* Offset from start of dylib_command to the path string */
    uint32_t timestamp;
    uint32_t current_version;
    uint32_t compat_version;
};

/* A complete LC_LOAD_DYLIB load command. The dylib path string follows
 * this structure in memory, at the byte offset given by dylib.name_offset.
 * The total allocation (cmdsize) is padded so the path string area is often
 * much larger than the actual path — this slack space is what allows us to
 * write a replacement path without resizing the load command. */
struct dylib_command {
    uint32_t cmd;          /* LC_LOAD_DYLIB (0xc) */
    uint32_t cmdsize;      /* Total size including the trailing path string */
    struct dylib dylib;
};

/*
 * Byte-swap a 32-bit value from big-endian to little-endian (or vice versa).
 * Needed because FAT headers are always stored in big-endian (network) byte
 * order, but iOS ARM CPUs are little-endian. The Mach-O headers within each
 * slice are native-endian and do NOT need swapping.
 */
static uint32_t swap32(uint32_t v) {
    return ((v & 0xFF) << 24) |
           ((v & 0xFF00) << 8) |
           ((v & 0xFF0000) >> 8) |
           ((v & 0xFF000000) >> 24);
}

/*
 * Frameworks whose LC_LOAD_DYLIB entries we redirect to iOS7Stubs.dylib.
 *
 * Category 1 — Absent / not loadable on iOS 6:
 *   StoreKit:  Its dylib is not usable from the iOS 6 shared cache.
 *              dyld fails to load it, crashing the app at launch.
 *   WebKit:    Did not exist until iOS 8. Any reference to it is fatal.
 *
 * Category 2 — Present on iOS 6 but missing iOS 7+ symbol exports:
 *   UIKit:           Missing symbols like UIActivityTypeAddToReadingList that
 *                    CTRM v1.2.0+ references. Our stubs dylib re-exports the
 *                    real UIKit via LC_REEXPORT_DYLIB so every existing UIKit
 *                    symbol still resolves, then provides the missing ones.
 *                    (Added in commit c4fc50d.)
 *   CoreTelephony:   Same approach — re-exports the real framework and adds
 *                    missing constants like CTRadioAccessTechnologyLTE.
 *                    (Added in commit c4fc50d.)
 *
 * IMPORTANT: Do NOT add Accounts, AdSupport, or Social to this list.
 * Those frameworks are fully present in the iOS 6 dyld shared cache. Redirecting
 * them breaks Mach-O two-level namespace ordinal binding: the app's symbol
 * references carry ordinal indices that expect the real framework images. When we
 * substitute a different dylib, the ordinals point to the wrong image, causing
 * crashes (specifically in -[BCOVCuePoint compare:] on CTRM v1.4.2).
 * This was discovered and fixed in commit b616ab2.
 */
static const char *redirect_frameworks[] = {
    "StoreKit", "WebKit",
    "UIKit", "CoreTelephony"
};
#define NUM_REDIRECT (sizeof(redirect_frameworks) / sizeof(redirect_frameworks[0]))

/*
 * Check whether a dylib path (e.g., "/System/Library/Frameworks/StoreKit.framework/StoreKit")
 * refers to one of our redirect targets. We use strstr() rather than an exact match so that
 * we don't need to hard-code the full /System/Library/Frameworks/... paths — just the
 * framework name substring is enough.
 */
static int is_redirect_framework(const char *path) {
    for (unsigned i = 0; i < NUM_REDIRECT; i++) {
        if (strstr(path, redirect_frameworks[i])) return 1;
    }
    return 0;
}

/*
 * Patch all matching LC_LOAD_DYLIB entries within a single Mach-O slice.
 *
 * Parameters:
 *   base         - Pointer to the start of the mmap'd file
 *   slice_offset - Byte offset of this Mach-O slice within the file (0 for thin binaries)
 *   slice_size   - Size of this slice in bytes
 *   replacement  - The new dylib path to write (e.g., "/usr/lib/iOS7Stubs.dylib")
 *
 * Returns 0 on success, -1 on error.
 *
 * The patching strategy is simple: walk the load command list, find every
 * LC_LOAD_DYLIB that references a framework we need to redirect, and overwrite
 * the path string in-place. This works because:
 *
 *   1. LC_LOAD_DYLIB commands have a fixed cmdsize that includes padding after
 *      the path string. The original paths are long (e.g., 53 bytes for
 *      "/System/Library/Frameworks/StoreKit.framework/StoreKit") while our
 *      replacement is short (25 bytes for "/usr/lib/iOS7Stubs.dylib"), so
 *      there is always room.
 *
 *   2. We zero out the entire path area before writing the new path. This is
 *      not strictly necessary (the null terminator is sufficient) but keeps the
 *      binary clean and makes hex-dump inspection easier.
 *
 *   3. We don't change cmdsize or any other load command field — only the path
 *      bytes. This means the overall load command layout is unchanged, which
 *      avoids needing to re-codesign or adjust offsets.
 */
static int patch_missing_dylibs_in_slice(uint8_t *base, uint32_t slice_offset, uint32_t slice_size,
                                          const char *replacement) {
    struct mach_header *mh = (struct mach_header *)(base + slice_offset);

    /* Verify we are looking at a valid 32-bit Mach-O. arm64 would have
     * MH_MAGIC_64 (0xfeedfacf) and is not patchable for our purposes. */
    if (mh->magic != MH_MAGIC) {
        fprintf(stderr, "Error: Bad Mach-O magic at offset %u\n", slice_offset);
        return -1;
    }

    printf("  Mach-O: %u load commands, %u bytes\n", mh->ncmds, mh->sizeofcmds);

    /* Load commands immediately follow the mach_header in memory. */
    uint8_t *cmd_ptr = (uint8_t *)(mh + 1);
    int patched = 0;

    /* Iterate through every load command in this Mach-O. Each command starts
     * with a generic load_command header (cmd + cmdsize), and we advance by
     * cmdsize bytes to reach the next one. */
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        struct load_command *lc = (struct load_command *)cmd_ptr;

        if (lc->cmd == LC_LOAD_DYLIB) {
            struct dylib_command *dc = (struct dylib_command *)cmd_ptr;

            /* The dylib path string lives at (start of command + name_offset).
             * Typically name_offset is 24 (sizeof(dylib_command)), meaning the
             * string starts right after the fixed fields. */
            char *name = (char *)cmd_ptr + dc->dylib.name_offset;

            if (is_redirect_framework(name)) {
                printf("  Found: %s\n", name);

                /* Calculate how many bytes are available for the path string.
                 * This is the total command size minus the offset where the
                 * string begins. The replacement MUST fit in this space because
                 * we cannot resize load commands without rewriting the entire
                 * Mach-O (and invalidating code signatures, offsets, etc.). */
                uint32_t name_space = dc->cmdsize - dc->dylib.name_offset;
                uint32_t new_len = strlen(replacement) + 1; /* +1 for null terminator */

                if (new_len > name_space) {
                    fprintf(stderr, "Error: Replacement path too long (%u > %u)\n",
                            new_len, name_space);
                    return -1;
                }

                /* Zero out the entire path area first for cleanliness, then
                 * write the new path. This ensures no remnants of the old path
                 * remain in the binary (useful for hex-dump inspection). */
                memset(name, 0, name_space);
                memcpy(name, replacement, new_len);

                printf("  Patched -> %s\n", replacement);
                patched++;
            }
        }

        /* Advance to the next load command. cmdsize includes the size of the
         * load_command header itself, so this always moves forward. */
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

    /* Default replacement path. This is where iOS7Stubs.dylib gets installed
     * by the .deb package on a jailbroken device. At 25 bytes (including null
     * terminator), it is always shorter than any original framework path
     * (shortest is ~45 bytes), guaranteeing it fits in the existing space. */
    const char *replacement = argc > 2 ? argv[2] : "/usr/lib/iOS7Stubs.dylib";

    /* Open the binary read-write and memory-map it. We use MAP_SHARED so that
     * our in-memory modifications are written back to the file. This avoids
     * having to do explicit seek/write calls — we can just modify bytes in
     * the mmap'd region and msync when done. */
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

    /* Read the first 4 bytes to determine whether this is a FAT (universal)
     * binary or a thin (single-architecture) Mach-O.
     *
     * FAT_MAGIC (0xbebafeca): FAT universal binary. CTRM v1.0.0 is FAT with
     *   armv6 + armv7 slices. We need to locate and patch only the armv7 slice
     *   because that's what iOS 6.1.3 on iPad 2/4 executes.
     *
     * MH_MAGIC (0xfeedface): Thin 32-bit Mach-O. CTRM v1.1.0 through v1.8.1
     *   ship as thin armv7 binaries.
     *
     * Anything else (e.g., 0xfeedfacf for 64-bit): Not patchable. CTRM v1.9.0+
     *   are arm64-only and require iOS 7+ regardless. */
    uint32_t magic = *(uint32_t *)data;
    int result = -1;

    if (magic == FAT_MAGIC) {
        /* FAT binary — the header and arch descriptors are big-endian, so every
         * field must be byte-swapped before use on our little-endian ARM CPU. */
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

            /* We only care about armv7 (cputype=12, cpusubtype & 0xFF == 9).
             * The mask with 0xFF strips the ABI flags in the upper bits of
             * cpusubtype, which are irrelevant for architecture identification. */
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
        /* Thin Mach-O — the entire file is a single armv7 Mach-O.
         * Slice starts at offset 0 and spans the whole file. */
        printf("Thin Mach-O binary\n");
        result = patch_missing_dylibs_in_slice(data, 0, st.st_size, replacement);
    } else {
        fprintf(stderr, "Error: Unknown file format (magic: 0x%08x)\n", magic);
    }

    /* Flush modifications to disk. MAP_SHARED means our writes go to the
     * underlying file, but msync ensures they are flushed before we exit.
     * Without this, changes could be lost if the system crashes. */
    if (result == 0) {
        msync(data, st.st_size, MS_SYNC);
        printf("Binary patched successfully.\n");
    }

    munmap(data, st.st_size);
    close(fd);

    return result == 0 ? 0 : 1;
}
