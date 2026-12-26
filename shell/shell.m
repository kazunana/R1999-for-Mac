/*
 * shell.m —— 重返未来:1999 (macCatalyst / PlayCover) 自定义启动壳
 *
 * 核心能力：
 *   1) 动态特征码扫描 UnityFramework（无需硬编码偏移，跨 4.0 / 4.1+ / 多区服自动适配）
 *      - 定位 ZProj.ScreenAdaption.WHRateThreshold（0.01f -> 0.7537f），移除黑边遮罩
 *      - 解码紧邻的 ADRP + LDR 指令精确推导 DesignWidth / DesignHeight 地址
 *   2) 运行时配置驱动（读取 ~/Library/Application Support/R1999Mac/config.plist）
 *      - 去黑边开关、设计分辨率模式（16:9 原生 / 16:10 MacBook / 4:3 iPad / 自定义）
 *      - 可选 CADisplayLink 帧率上限（默认不干预，支持 60Hz / 实验性 120Hz）
 *      - NSURLSession 后台下载修复（解决 macCatalyst 热更新卡死）
 *      - 可选 IPv4 强制兜底（解决无 IPv6 路由环境下的 Network is unreachable）
 *   3) PlayTools 兜底加载 + 结构化启动诊断日志（shell-last-run.log）
 *
 * 关键注意事项：
 *   - 绝不调用 setDataBundleId:，否则 Unity 会去 UnityFramework.framework/Data/ 找
 *     global-metadata.dat，导致 IL2CPP 初始化失败退出。
 *   - 入口由 entry.s 的 0x1200 护栏保护，避免 PlayCover 注入路径字符串覆写代码。
 *
 * 返回值约定：
 *   0  = 控制权已交给 Unity
 *   11 = 找不到 UnityFramework 类
 *   12 = UnityFramework.framework 加载失败 / getInstance 返回 nil
 */

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <libkern/OSCacheControl.h>
#import <mach/mach.h>
#import <mach/vm_map.h>
#import <mach/vm_prot.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/ldsyms.h>
#import <netdb.h>
#import <pwd.h>
#import <sys/socket.h>
#import <sys/stat.h>
#import <math.h>
#import <stdio.h>
#import <stdlib.h>
#import <stdarg.h>
#import <stdint.h>
#import <string.h>
#import <unistd.h>

/* ============================ 常量 ============================ */

/* 阈值补丁指令模板（movk wRd, #0x3f40, lsl #16 -> 0x3f40d70a ≈ 0.7537f） */
#define R1999_INSN_MOVZ_MASK     0xFFFFFFE0U
#define R1999_INSN_MOVZ_D70A     0x529AE140U   /* mov  wRd, #0xd70a          */
#define R1999_INSN_MOVK_ORIG     0x72A78460U   /* movk wRd, #0x3c23, lsl #16 */
#define R1999_INSN_MOVK_PATCHED  0x72A7E800U   /* movk wRd, #0x3f40, lsl #16 */
#define R1999_INSN_STR_MASK      0xFFFFFC1FU
#define R1999_INSN_STR_OFF8      0xB9000800U   /* str  wRd, [xRn, #8]        */

#define R1999_DESIGN_W_MIN       640.0f
#define R1999_DESIGN_W_MAX       7680.0f
#define R1999_DESIGN_H_MIN       480.0f
#define R1999_DESIGN_H_MAX       4320.0f

#define R1999_PROT_RWX           (VM_PROT_READ | VM_PROT_WRITE | VM_PROT_EXECUTE | VM_PROT_COPY)
#define R1999_PROT_RX            (VM_PROT_READ | VM_PROT_EXECUTE)
#define R1999_PROT_RW            (VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY)
#define R1999_PAGE_MASK          (~(uintptr_t)0x3FFFULL)
#define R1999_PATCH_PAGE_SIZE    ((vm_size_t)0x4000)

static NSString *const kUnityFrameworkDirName = @"/Frameworks/UnityFramework.framework";
static NSString *const kSupportRelDir = @"Library/Application Support/R1999Mac";

/* ============================ 运行时配置 ============================ */

typedef struct {
    BOOL removeLetterbox;
    BOOL overrideDesignResolution;
    float designWidth;
    float designHeight;
    NSInteger fpsCap; /* 0 = 不干预, 60 / 120 = 限制上限 */
    BOOL fixBackgroundDownload;
    BOOL forceIPv4;
    BOOL enableMetalHUD;
    uint64_t cachedThresholdOffset;
    uint64_t cachedDesignOffset;
    char cachedUnityUUID[40];
} R1999RuntimeConfig;

static R1999RuntimeConfig gConfig;
static volatile BOOL gForceIPv4 = NO;
static FILE *gLogFile = NULL;

/* ============================== 日志 ============================== */

static void r1999_log_open(void)
{
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:kSupportRelDir];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    NSString *logPath = [dir stringByAppendingPathComponent:@"shell-last-run.log"];
    gLogFile = fopen(logPath.fileSystemRepresentation, "w");
}

static void r1999_log(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fflush(stderr);

    if (gLogFile != NULL) {
        va_list ap2;
        va_start(ap2, fmt);
        vfprintf(gLogFile, fmt, ap2);
        va_end(ap2);
        fflush(gLogFile);
    }
}

/* ============================ 配置加载 ============================ */

static void r1999_load_config(void)
{
    memset(&gConfig, 0, sizeof(gConfig));
    gConfig.removeLetterbox = YES;
    gConfig.overrideDesignResolution = NO; /* 默认保留 1920x1080，16:9 零变形 */
    gConfig.designWidth = 1920.0f;
    gConfig.designHeight = 1080.0f;
    gConfig.fpsCap = 0;                    /* 默认不干预帧率，稳定优先 */
    gConfig.fixBackgroundDownload = YES;
    gConfig.forceIPv4 = NO;
    gConfig.enableMetalHUD = NO;

    /* 配置读取优先级：
     *   1) 沙盒容器内覆写 (NSHomeDirectory()/Library/Application Support/R1999Mac/config.plist)
     *   2) 随 .app 打包的配置 (r1999-config.plist，macOS 27 沙盒下无 TCC 限制；若二者均存在且打包文件更新则优先)
     *   3) 宿主机目录兜底 (getpwuid(getuid())->pw_dir/Library/Application Support/R1999Mac/config.plist) */
    NSString *homeDir = NSHomeDirectory();
    NSString *dir = [homeDir stringByAppendingPathComponent:kSupportRelDir];
    NSString *sandboxPath = [dir stringByAppendingPathComponent:@"config.plist"];
    NSDictionary *sandboxDict = [NSDictionary dictionaryWithContentsOfFile:sandboxPath];

    NSString *bundledPath = [[NSBundle mainBundle] pathForResource:@"r1999-config" ofType:@"plist"];
    if (bundledPath == nil) {
        NSString *bundleDir = [[NSBundle mainBundle] bundlePath];
        if (bundleDir.length > 0) {
            bundledPath = [bundleDir stringByAppendingPathComponent:@"r1999-config.plist"];
        }
    }
    NSDictionary *bundledDict = (bundledPath.length > 0)
        ? [NSDictionary dictionaryWithContentsOfFile:bundledPath]
        : nil;

    NSString *cfgPath = sandboxPath;
    NSDictionary *dict = sandboxDict;
    if (sandboxDict != nil && bundledDict != nil) {
        struct stat sbSandbox, sbBundled;
        if (stat(sandboxPath.fileSystemRepresentation, &sbSandbox) == 0 &&
            stat(bundledPath.fileSystemRepresentation, &sbBundled) == 0 &&
            (sbBundled.st_mtimespec.tv_sec > sbSandbox.st_mtimespec.tv_sec ||
             (sbBundled.st_mtimespec.tv_sec == sbSandbox.st_mtimespec.tv_sec &&
              sbBundled.st_mtimespec.tv_nsec > sbSandbox.st_mtimespec.tv_nsec))) {
            cfgPath = bundledPath;
            dict = bundledDict;
        }
    } else if (dict == nil && bundledDict != nil) {
        cfgPath = bundledPath;
        dict = bundledDict;
    }

    if (dict == nil) {
        struct passwd *pw = getpwuid(getuid());
        if (pw != NULL && pw->pw_dir != NULL && pw->pw_dir[0] != '\0') {
            NSString *realHome = [NSString stringWithUTF8String:pw->pw_dir];
            if (realHome != nil && ![realHome isEqualToString:homeDir]) {
                NSString *fallbackPath = [[realHome stringByAppendingPathComponent:kSupportRelDir]
                                          stringByAppendingPathComponent:@"config.plist"];
                NSDictionary *fallbackDict = [NSDictionary dictionaryWithContentsOfFile:fallbackPath];
                if (fallbackDict != nil) {
                    cfgPath = fallbackPath;
                    dict = fallbackDict;
                }
            }
        }
    }
    if (dict != nil) {
        r1999_log("[r1999shell] 已加载配置: %s\n", cfgPath.fileSystemRepresentation);

        if (dict[@"removeLetterbox"] != nil) {
            gConfig.removeLetterbox = [dict[@"removeLetterbox"] boolValue];
        }
        if (dict[@"fixBackgroundDownload"] != nil) {
            gConfig.fixBackgroundDownload = [dict[@"fixBackgroundDownload"] boolValue];
        }
        if (dict[@"forceIPv4"] != nil) {
            gConfig.forceIPv4 = [dict[@"forceIPv4"] boolValue];
        }
        if (dict[@"enableMetalHUD"] != nil) {
            gConfig.enableMetalHUD = [dict[@"enableMetalHUD"] boolValue];
        }

        NSString *resMode = dict[@"designResolutionMode"];
        if ([resMode isEqualToString:@"macbook16x10"]) {
            gConfig.overrideDesignResolution = YES;
            gConfig.designWidth = 1728.0f;
            gConfig.designHeight = 1080.0f;
        } else if ([resMode isEqualToString:@"ipad4x3"]) {
            gConfig.overrideDesignResolution = YES;
            gConfig.designWidth = 1440.0f;
            gConfig.designHeight = 1080.0f;
        } else if ([resMode isEqualToString:@"custom"]) {
            float cw = [dict[@"customDesignWidth"] floatValue];
            float ch = [dict[@"customDesignHeight"] floatValue];
            if (cw >= 640.0f && cw <= 7680.0f && ch >= 480.0f && ch <= 4320.0f) {
                gConfig.overrideDesignResolution = YES;
                gConfig.designWidth = cw;
                gConfig.designHeight = ch;
            }
        } else {
            gConfig.overrideDesignResolution = NO;
        }

        NSString *fpsMode = dict[@"fpsCapMode"];
        if ([fpsMode isEqualToString:@"cap60"]) {
            gConfig.fpsCap = 60;
        } else if ([fpsMode isEqualToString:@"cap120"]) {
            gConfig.fpsCap = 120;
        } else {
            gConfig.fpsCap = 0;
        }

        if (dict[@"cachedThresholdOffset"] != nil) {
            gConfig.cachedThresholdOffset = [dict[@"cachedThresholdOffset"] unsignedLongLongValue];
        }
        if (dict[@"cachedDesignOffset"] != nil) {
            gConfig.cachedDesignOffset = [dict[@"cachedDesignOffset"] unsignedLongLongValue];
        }
        NSString *uuid = dict[@"cachedUnityUUID"];
        if ([uuid isKindOfClass:[NSString class]] && uuid.length > 0 && uuid.length < sizeof(gConfig.cachedUnityUUID)) {
            strlcpy(gConfig.cachedUnityUUID, uuid.UTF8String, sizeof(gConfig.cachedUnityUUID));
        }
    } else {
        r1999_log("[r1999shell] 未找到配置文件，使用默认策略（去黑边=开, 16:9原生, 后台下载修复=开）\n");
    }

    /* 环境变量覆盖（方便 CLI 调试） */
    const char *envNoLetterbox = getenv("R1999_DISABLE_LETTERBOX_PATCH");
    if (envNoLetterbox != NULL && strcmp(envNoLetterbox, "1") == 0) {
        gConfig.removeLetterbox = NO;
    }
    const char *envIPv4 = getenv("R1999_FORCE_IPV4");
    if (envIPv4 != NULL && strcmp(envIPv4, "1") == 0) {
        gConfig.forceIPv4 = YES;
    }
    const char *envFPS = getenv("R1999_FPS_CAP");
    if (envFPS != NULL) {
        long v = strtol(envFPS, NULL, 10);
        if (v == 60 || v == 120) {
            gConfig.fpsCap = (NSInteger)v;
        }
    }
    const char *envMetalHUD = getenv("R1999_METAL_HUD");
    if (envMetalHUD != NULL && strcmp(envMetalHUD, "1") == 0) {
        gConfig.enableMetalHUD = YES;
    }

    gForceIPv4 = gConfig.forceIPv4;
    r1999_log("[r1999shell] 策略: removeLetterbox=%d designOverride=%d(%.0fx%.0f) fpsCap=%ld bgDownloadFix=%d forceIPv4=%d metalHUD=%d\n",
              gConfig.removeLetterbox,
              gConfig.overrideDesignResolution,
              gConfig.designWidth,
              gConfig.designHeight,
              (long)gConfig.fpsCap,
              gConfig.fixBackgroundDownload,
              gConfig.forceIPv4,
              gConfig.enableMetalHUD);
}

/* ====================== 1) 可选 IPv4 兜底 interpose ====================== */

static int r1999_getaddrinfo(const char *hostname,
                             const char *servname,
                             const struct addrinfo *hints,
                             struct addrinfo **res)
{
    if (!gForceIPv4) {
        return getaddrinfo(hostname, servname, hints, res);
    }

    struct addrinfo localHints;
    if (hints != NULL) {
        localHints = *hints;
        if (localHints.ai_family == AF_UNSPEC) {
            localHints.ai_family = AF_INET;
        }
    } else {
        memset(&localHints, 0, sizeof(localHints));
        localHints.ai_family = AF_INET;
    }
    return getaddrinfo(hostname, servname, &localHints, res);
}

__attribute__((used, section("__DATA,__interpose")))
static struct {
    const void *replacement;
    const void *original;
} gR1999InterposeGetAddrInfo = {
    (const void *)r1999_getaddrinfo,
    (const void *)getaddrinfo
};

/* ============== 2) NSURLSession 后台下载修复 ============== */

/* macCatalyst 下 backgroundSessionConfigurationWithIdentifier: 不会正常回调 delegate，
 * 导致游戏热更新卡在 629 KB 并报 Network is unreachable。改为返回 defaultSessionConfiguration。 */
static void r1999_hook_background_session(void)
{
    if (!gConfig.fixBackgroundDownload) {
        r1999_log("[r1999shell] NSURLSession 后台下载修复已关闭\n");
        return;
    }

    Class cls = NSClassFromString(@"NSURLSessionConfiguration");
    if (cls == Nil) {
        r1999_log("[r1999shell] 找不到 NSURLSessionConfiguration，跳过下载修复\n");
        return;
    }

    SEL bgSel = sel_registerName("backgroundSessionConfigurationWithIdentifier:");
    Method m = class_getClassMethod(cls, bgSel);
    if (m == NULL) {
        r1999_log("[r1999shell] 找不到 backgroundSessionConfigurationWithIdentifier:\n");
        return;
    }

    id block = ^id(id selfCls, NSString *identifier) {
        (void)identifier;
        return [NSURLSessionConfiguration defaultSessionConfiguration];
    };
    IMP replacement = imp_implementationWithBlock(block);
    method_setImplementation(m, replacement);
    r1999_log("[r1999shell] NSURLSession background -> default 修复已启用\n");
}

/* ====================== 3) 可选 CADisplayLink 帧率 hook ====================== */

/* 与 QuartzCore 的 CAFrameRateRange 二进制完全一致（ARM64 HFA: s0/s1/s2） */
typedef struct {
    float minimum;
    float maximum;
    float preferred;
} R1999FrameRateRange;

static void r1999_hook_displaylink(void)
{
    if (gConfig.fpsCap <= 0) {
        r1999_log("[r1999shell] 帧率策略为默认，不干预 CADisplayLink\n");
        return;
    }

    Class cls = NSClassFromString(@"CADisplayLink");
    if (cls == Nil) {
        dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_LAZY | RTLD_GLOBAL);
        cls = NSClassFromString(@"CADisplayLink");
    }
    if (cls == Nil) {
        r1999_log("[r1999shell] CADisplayLink 不存在，跳过帧率 hook\n");
        return;
    }

    NSInteger cap = gConfig.fpsCap;
    SEL fpsSel = sel_registerName("setPreferredFramesPerSecond:");
    SEL rangeSel = sel_registerName("setPreferredFrameRateRange:");
    SEL createSel = sel_registerName("displayLinkWithTarget:selector:");

    BOOL hookedFPS = NO;
    BOOL hookedRange = NO;
    BOOL hookedCreate = NO;

    IMP origFPS = NULL;
    IMP origRange = NULL;

    Method mFPS = class_getInstanceMethod(cls, fpsSel);
    if (mFPS != NULL) {
        origFPS = method_getImplementation(mFPS);
        id fpsBlock = ^(id selfObj, NSInteger fps) {
            NSInteger target = fps;
            if (cap == 120) {
                if (fps <= 0 || fps >= 24) {
                    target = 120;
                }
            } else if (cap == 60) {
                if (fps <= 0 || fps > 60) {
                    target = 60;
                }
            } else if (target <= 0 || target > cap) {
                target = cap;
            }

            static BOOL loggedFPS = NO;
            if (!loggedFPS) {
                loggedFPS = YES;
                r1999_log("[r1999shell] CADisplayLink setPreferredFramesPerSecond: %ld -> %ld\n",
                          (long)fps, (long)target);
            }
            ((void (*)(id, SEL, NSInteger))origFPS)(selfObj, fpsSel, target);
        };
        method_setImplementation(mFPS, imp_implementationWithBlock(fpsBlock));
        hookedFPS = YES;
    }

    Method mRange = class_getInstanceMethod(cls, rangeSel);
    if (mRange != NULL) {
        origRange = method_getImplementation(mRange);
        id rangeBlock = ^(id selfObj, R1999FrameRateRange range) {
            R1999FrameRateRange target = range;
            if (cap == 120) {
                target.minimum = 60.0f;
                target.maximum = 120.0f;
                target.preferred = 120.0f;
            } else if (cap == 60) {
                if (target.maximum <= 0.0f || target.maximum > 60.0f) {
                    target.maximum = 60.0f;
                }
                if (target.preferred <= 0.0f || target.preferred > target.maximum) {
                    target.preferred = target.maximum;
                }
                if (target.minimum > target.maximum) {
                    target.minimum = target.maximum;
                }
            }

            static BOOL loggedRange = NO;
            if (!loggedRange) {
                loggedRange = YES;
                r1999_log("[r1999shell] CADisplayLink setPreferredFrameRateRange: {%.0f, %.0f, %.0f} -> {%.0f, %.0f, %.0f}\n",
                          range.minimum, range.maximum, range.preferred,
                          target.minimum, target.maximum, target.preferred);
            }
            ((void (*)(id, SEL, R1999FrameRateRange))origRange)(selfObj, rangeSel, target);
        };
        method_setImplementation(mRange, imp_implementationWithBlock(rangeBlock));
        hookedRange = YES;
    }

    Method mCreate = class_getClassMethod(cls, createSel);
    if (mCreate != NULL) {
        IMP origCreate = method_getImplementation(mCreate);
        id createBlock = ^id(id selfCls, id target, SEL selector) {
            id link = ((id (*)(id, SEL, id, SEL))origCreate)(selfCls, createSel, target, selector);
            if (link != nil && cap == 120) {
                static BOOL loggedCreate = NO;
                if ([link respondsToSelector:rangeSel]) {
                    R1999FrameRateRange r = { 60.0f, 120.0f, 120.0f };
                    if (origRange != NULL) {
                        ((void (*)(id, SEL, R1999FrameRateRange))origRange)(link, rangeSel, r);
                    } else {
                        ((void (*)(id, SEL, R1999FrameRateRange))objc_msgSend)(link, rangeSel, r);
                    }
                    if (!loggedCreate) {
                        loggedCreate = YES;
                        r1999_log("[r1999shell] CADisplayLink 创建即预设 range={60, 120, 120}\n");
                    }
                } else if ([link respondsToSelector:fpsSel]) {
                    if (origFPS != NULL) {
                        ((void (*)(id, SEL, NSInteger))origFPS)(link, fpsSel, 120);
                    } else {
                        ((void (*)(id, SEL, NSInteger))objc_msgSend)(link, fpsSel, 120);
                    }
                    if (!loggedCreate) {
                        loggedCreate = YES;
                        r1999_log("[r1999shell] CADisplayLink 创建即预设 fps=120\n");
                    }
                }
            }
            return link;
        };
        method_setImplementation(mCreate, imp_implementationWithBlock(createBlock));
        hookedCreate = YES;
    }

    r1999_log("[r1999shell] CADisplayLink 帧率 hook 已启用 (target=%ld, fps=%d, range=%d, create=%d)\n",
              (long)cap, hookedFPS, hookedRange, hookedCreate);
}

/* =================== 4) UnityFramework 动态扫描与内存补丁 =================== */

#define R1999_MAX_CODE_SECTIONS  16

typedef struct {
    uintptr_t start;
    size_t size;
    char name[17];
} UnityCodeSection;

typedef struct {
    UnityCodeSection sections[R1999_MAX_CODE_SECTIONS];
    size_t sectionCount;
    uintptr_t imageBase;
    intptr_t slide;
    char uuidStr[40];
} UnityImageInfo;

static BOOL r1999_parse_unity_image(const struct mach_header_64 *hdr,
                                    intptr_t slide,
                                    UnityImageInfo *outInfo)
{
    memset(outInfo, 0, sizeof(*outInfo));
    outInfo->imageBase = (uintptr_t)hdr;
    outInfo->slide = slide;

    const uint8_t *cursor = (const uint8_t *)(hdr + 1);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cursor;
        if (lc->cmdsize == 0) {
            break;
        }
        if (lc->cmd == LC_UUID && lc->cmdsize >= sizeof(struct uuid_command)) {
            const struct uuid_command *uc = (const struct uuid_command *)lc;
            snprintf(outInfo->uuidStr, sizeof(outInfo->uuidStr),
                     "%02X%02X%02X%02X-%02X%02X-%02X%02X-%02X%02X-%02X%02X%02X%02X%02X%02X",
                     uc->uuid[0], uc->uuid[1], uc->uuid[2], uc->uuid[3],
                     uc->uuid[4], uc->uuid[5], uc->uuid[6], uc->uuid[7],
                     uc->uuid[8], uc->uuid[9], uc->uuid[10], uc->uuid[11],
                     uc->uuid[12], uc->uuid[13], uc->uuid[14], uc->uuid[15]);
        } else if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64)) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strncmp(seg->segname, "__TEXT", 16) == 0) {
                const struct section_64 *sects = (const struct section_64 *)(seg + 1);
                for (uint32_t s = 0; s < seg->nsects; s++) {
                    BOOL isExec = ((sects[s].flags & (S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS)) != 0) ||
                                  strncmp(sects[s].sectname, "__text", 16) == 0 ||
                                  strncmp(sects[s].sectname, "il2cpp", 16) == 0;
                    if (!isExec || sects[s].size < 12) {
                        continue;
                    }
                    if (outInfo->sectionCount >= R1999_MAX_CODE_SECTIONS) {
                        break;
                    }
                    UnityCodeSection sec;
                    memset(&sec, 0, sizeof(sec));
                    sec.start = (uintptr_t)(sects[s].addr + (uint64_t)slide);
                    sec.size = (size_t)sects[s].size;
                    memcpy(sec.name, sects[s].sectname, 16);
                    sec.name[16] = '\0';

                    /* 优先将 il2cpp 置于首位，同时保留全部 __TEXT 可执行节 */
                    if (strcmp(sec.name, "il2cpp") == 0 && outInfo->sectionCount > 0) {
                        outInfo->sections[outInfo->sectionCount++] = outInfo->sections[0];
                        outInfo->sections[0] = sec;
                    } else {
                        outInfo->sections[outInfo->sectionCount++] = sec;
                    }
                }
            }
        }
        cursor += lc->cmdsize;
    }
    return outInfo->sectionCount > 0;
}

static BOOL r1999_match_threshold_seq(const uint32_t *w, BOOL exactW9, uint32_t *outRd)
{
    uint32_t w0 = w[0];
    uint32_t w1 = w[1];
    uint32_t w2 = w[2];

    if (exactW9) {
        if (w0 == 0x529AE149U &&
            (w1 == 0x72A78469U || w1 == 0x72A7E809U) &&
            w2 == 0xB9000909U) {
            if (outRd != NULL) *outRd = 9;
            return YES;
        }
        return NO;
    }

    if ((w0 & R1999_INSN_MOVZ_MASK) != R1999_INSN_MOVZ_D70A) {
        return NO;
    }
    uint32_t rd = w0 & 0x1FU;
    if ((w1 & R1999_INSN_MOVZ_MASK) != R1999_INSN_MOVK_ORIG &&
        (w1 & R1999_INSN_MOVZ_MASK) != R1999_INSN_MOVK_PATCHED) {
        return NO;
    }
    if ((w1 & 0x1FU) != rd) {
        return NO;
    }
    if ((w2 & R1999_INSN_STR_MASK) != (R1999_INSN_STR_OFF8 | rd)) {
        return NO;
    }
    if (outRd != NULL) *outRd = rd;
    return YES;
}

/* 从阈值指令序列前两条指令 (ADRP Xn, page; LDR D0, [Xn, #off]) 精确解码 DesignWidth/Height 地址 */
static uintptr_t r1999_decode_design_addr(uintptr_t seqAddr)
{
    const uint32_t *prev = (const uint32_t *)(seqAddr - 12);
    uint32_t adrp = prev[0];
    uint32_t ldr  = prev[1];

    if ((adrp & 0x9F000000U) != 0x90000000U) {
        return 0;
    }
    uint32_t rd = adrp & 0x1FU;
    /* LDR Dt, [Xn, #imm12*8] : top 10 bits 1111110101 (0xFD400000), Rn = rd */
    if ((ldr & 0xFFC003E0U) != (0xFD400000U | (rd << 5))) {
        return 0;
    }

    uint64_t immlo = (adrp >> 29) & 0x3ULL;
    uint64_t immhi = (adrp >> 5) & 0x7FFFFULL;
    int64_t imm21 = (int64_t)((immhi << 2) | immlo);
    if (imm21 & (1LL << 20)) {
        imm21 |= ~((1LL << 21) - 1);
    }

    uintptr_t pcPage = (seqAddr - 12) & ~(uintptr_t)0xFFFULL;
    uintptr_t targetPage = (uintptr_t)((int64_t)pcPage + (imm21 << 12));
    uint64_t imm12 = (ldr >> 10) & 0xFFFULL;
    return targetPage + (uintptr_t)(imm12 * 8ULL);
}

static BOOL r1999_protect_page(uintptr_t addr, vm_prot_t prot)
{
    vm_address_t page = (vm_address_t)(addr & R1999_PAGE_MASK);
    kern_return_t kr = vm_protect(mach_task_self(),
                                  page,
                                  R1999_PATCH_PAGE_SIZE,
                                  FALSE,
                                  prot);
    if (kr != KERN_SUCCESS) {
        r1999_log("[r1999shell] vm_protect(0x%lx, 0x%x) 失败 kr=%d\n",
                  (unsigned long)page, (unsigned int)prot, (int)kr);
        return NO;
    }
    return YES;
}

static int r1999_patch_unity_image(const struct mach_header_64 *hdr, intptr_t slide)
{
    UnityImageInfo info;
    if (!r1999_parse_unity_image(hdr, slide, &info)) {
        r1999_log("[r1999shell] 无法解析 UnityFramework __TEXT 可执行节\n");
        return 0;
    }
    r1999_log("[r1999shell] UnityFramework UUID=%s 可执行节数=%zu\n",
              info.uuidStr, info.sectionCount);
    for (size_t s = 0; s < info.sectionCount; s++) {
        r1999_log("[r1999shell]   __TEXT,%s = 0x%lx (+0x%lx, %zu B)\n",
                  info.sections[s].name,
                  (unsigned long)info.sections[s].start,
                  (unsigned long)(info.sections[s].start - info.imageBase),
                  info.sections[s].size);
    }

    uintptr_t seqAddr = 0;
    uintptr_t matchedSectionStart = 0;
    uint32_t matchedRd = 9;

    /* 快速路径：如果配置里缓存了同 UUID 的偏移且指令校验吻合，跳过全段扫描 */
    if (gConfig.cachedThresholdOffset >= 4 &&
        (gConfig.cachedThresholdOffset & 3ULL) == 0 &&
        gConfig.cachedUnityUUID[0] != '\0' &&
        strcmp(gConfig.cachedUnityUUID, info.uuidStr) == 0) {
        uintptr_t cand = info.imageBase + (uintptr_t)(gConfig.cachedThresholdOffset - 4);
        for (size_t s = 0; s < info.sectionCount; s++) {
            const UnityCodeSection *sec = &info.sections[s];
            if (cand >= sec->start && sec->size >= 12 &&
                cand - sec->start <= sec->size - 12) {
                if (r1999_match_threshold_seq((const uint32_t *)cand, NO, &matchedRd)) {
                    seqAddr = cand;
                    matchedSectionStart = sec->start;
                    r1999_log("[r1999shell] 命中缓存偏移 (__TEXT,%s) @ +0x%llx\n",
                              sec->name,
                              (unsigned long long)gConfig.cachedThresholdOffset);
                }
                break;
            }
        }
    }

    /* 动态扫描路径：遍历全部 __TEXT 可执行节（il2cpp 优先）；先精确匹配 w9，若无命中则做寄存器无关兜底扫描 */
    if (seqAddr == 0) {
        for (int pass = 0; pass < 2 && seqAddr == 0; pass++) {
            BOOL exact = (pass == 0);
            int hits = 0;
            uintptr_t lastHit = 0;
            uintptr_t lastSecStart = 0;
            const char *lastSecName = "";
            uint32_t lastRd = 9;

            for (size_t s = 0; s < info.sectionCount && hits <= 1; s++) {
                const UnityCodeSection *sec = &info.sections[s];
                const uint32_t *words = (const uint32_t *)sec->start;
                size_t count = sec->size / 4;

                for (size_t i = 0; i + 2 < count; i++) {
                    uint32_t rd = 0;
                    if (r1999_match_threshold_seq(&words[i], exact, &rd)) {
                        hits++;
                        lastHit = (uintptr_t)&words[i];
                        lastSecStart = sec->start;
                        lastSecName = sec->name;
                        lastRd = rd;
                        if (hits > 1) {
                            break;
                        }
                    }
                }
            }

            if (hits == 1) {
                seqAddr = lastHit;
                matchedSectionStart = lastSecStart;
                matchedRd = lastRd;
                r1999_log("[r1999shell] 动态特征码唯一命中 (pass=%d, __TEXT,%s, rd=w%u) @ +0x%lx\n",
                          pass, lastSecName, matchedRd,
                          (unsigned long)(seqAddr + 4 - info.imageBase));
            } else if (hits > 1) {
                r1999_log("[r1999shell] 特征码命中多处 (%d)，为安全起见跳过写入\n", hits);
                return 0;
            }
        }
    }

    if (seqAddr == 0) {
        r1999_log("[r1999shell] 未找到 WHRateThreshold 特征码（游戏适配逻辑可能已重构）\n");
        return 0;
    }

    int ok = 1;

    /* --- 4.1 补丁 WHRateThreshold (0.01f -> 0.7537f) --- */
    if (gConfig.removeLetterbox) {
        uintptr_t threshAddr = seqAddr + 4;
        uint32_t wantOrig = R1999_INSN_MOVK_ORIG | matchedRd;
        uint32_t wantNew  = R1999_INSN_MOVK_PATCHED | matchedRd;
        uint32_t cur = *(const uint32_t *)threshAddr;

        if (cur == wantNew) {
            r1999_log("[r1999shell] 黑边阈值已是 0.7537f（磁盘预补丁生效） @ +0x%lx\n",
                      (unsigned long)(threshAddr - info.imageBase));
        } else if (cur == wantOrig) {
            if (r1999_protect_page(threshAddr, R1999_PROT_RWX)) {
                *(uint32_t *)threshAddr = wantNew;
                sys_icache_invalidate((void *)threshAddr, sizeof(uint32_t));
                r1999_protect_page(threshAddr, R1999_PROT_RX);
                r1999_log("[r1999shell] 黑边阈值 0.01f -> 0.7537f @ +0x%lx\n",
                          (unsigned long)(threshAddr - info.imageBase));
            } else {
                r1999_log("[r1999shell] 运行时改写黑边阈值受限于 W^X 保护，请在助手中重新部署以应用磁盘预补丁\n");
                ok = 0;
            }
        } else {
            r1999_log("[r1999shell] 阈值指令异常: 0x%08x\n", cur);
            ok = 0;
        }
    } else {
        r1999_log("[r1999shell] 去黑边补丁已在配置中关闭\n");
    }

    /* --- 4.2 可选补丁 DesignWidth / DesignHeight --- */
    if (gConfig.overrideDesignResolution) {
        uintptr_t designAddr = 0;
        if (matchedSectionStart != 0 && seqAddr >= matchedSectionStart + 12) {
            designAddr = r1999_decode_design_addr(seqAddr);
        }
        if (designAddr == 0 && gConfig.cachedDesignOffset > 0 &&
            strcmp(gConfig.cachedUnityUUID, info.uuidStr) == 0) {
            designAddr = info.imageBase + (uintptr_t)gConfig.cachedDesignOffset;
        }

        if (designAddr != 0) {
            float *f = (float *)designAddr;
            float dw = f[0];
            float dh = f[1];
            float targetW = gConfig.designWidth;
            float targetH = gConfig.designHeight;
            if (fabsf(dw - targetW) < 0.5f && fabsf(dh - targetH) < 0.5f) {
                r1999_log("[r1999shell] 设计分辨率已是 %.0fx%.0f（磁盘预补丁生效） @ +0x%lx\n",
                          dw, dh, (unsigned long)(designAddr - info.imageBase));
            } else if (dw >= R1999_DESIGN_W_MIN && dw <= R1999_DESIGN_W_MAX &&
                       dh >= R1999_DESIGN_H_MIN && dh <= R1999_DESIGN_H_MAX) {
                if (r1999_protect_page(designAddr, R1999_PROT_RW)) {
                    f[0] = targetW;
                    f[1] = targetH;
                    r1999_log("[r1999shell] 设计分辨率 %.0fx%.0f -> %.0fx%.0f @ +0x%lx\n",
                              dw, dh, targetW, targetH,
                              (unsigned long)(designAddr - info.imageBase));
                } else {
                    r1999_log("[r1999shell] 运行时改写设计分辨率受限于内存写保护，请在助手中重新部署以应用磁盘预补丁\n");
                }
            } else {
                r1999_log("[r1999shell] 设计分辨率当前值为 %.1fx%.1f，超出安全范围，跳过改写\n",
                          dw, dh);
            }
        } else {
            r1999_log("[r1999shell] 未能解码 DesignWidth/DesignHeight 地址，保留原值\n");
        }
    }

    return ok;
}

static int r1999_patch_unityframework(void)
{
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (name == NULL || strstr(name, "UnityFramework") == NULL) {
            continue;
        }
        const struct mach_header *h = _dyld_get_image_header(i);
        if (h == NULL || h->magic != MH_MAGIC_64) {
            continue;
        }
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        r1999_log("[r1999shell] 命中 image: %s\n", name);
        return r1999_patch_unity_image((const struct mach_header_64 *)h, slide);
    }
    r1999_log("[r1999shell] 未找到已加载的 UnityFramework（将在 load 后再尝试）\n");
    return 0;
}

/* ======================== 5) PlayTools 兜底 ======================== */

static void r1999_ensure_playtools(void)
{
    if (objc_getClass("PlayLoader") != NULL) {
        r1999_log("[r1999shell] PlayTools 已通过弱链加载\n");
        return;
    }

    NSMutableArray<NSString *> *cands = [NSMutableArray array];
    NSString *home = NSHomeDirectory();
    if (home.length > 0) {
        [cands addObject:[home stringByAppendingString:
                            @"/Library/Frameworks/PlayTools.framework/PlayTools"]];
    }
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
    if (bundlePath.length > 0) {
        [cands addObject:[bundlePath stringByAppendingString:
                            @"/Frameworks/PlayTools.framework/PlayTools"]];
    }
    [cands addObject:@"/Applications/PlayCover.app/Contents/Frameworks/PlayTools.framework/PlayTools"];
    [cands addObject:@"/Library/Frameworks/PlayTools.framework/PlayTools"];
    [cands addObject:@"/usr/local/lib/PlayTools.framework/PlayTools"];

    for (NSString *path in cands) {
        if (dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL) != NULL) {
            r1999_log("[r1999shell] PlayTools 兜底加载成功: %s\n", path.fileSystemRepresentation);
            return;
        }
    }
    r1999_log("[r1999shell] 警告: PlayTools 未加载（鼠标点击可能无效）\n");
}

/* ======================== 6) 拉起 UnityFramework ======================== */

static int r1999_run_unity(int argc, char **argv, BOOL alreadyPatched)
{
    NSString *fwPath = [[[NSBundle mainBundle] bundlePath]
                        stringByAppendingString:kUnityFrameworkDirName];
    if (fwPath.length == 0) {
        r1999_log("[r1999shell] 拿不到 mainBundle 路径\n");
        return 12;
    }

    NSBundle *fw = [NSBundle bundleWithPath:fwPath];
    if (fw == nil) {
        r1999_log("[r1999shell] bundleWithPath 失败: %s\n", fwPath.fileSystemRepresentation);
        return 12;
    }
    if (!fw.isLoaded) {
        if (![fw load]) {
            r1999_log("[r1999shell] UnityFramework 加载失败\n");
            return 12;
        }
    }

    /* 如果前面启动时 UnityFramework 尚未映射，load 之后立刻补打内存补丁 */
    if (!alreadyPatched) {
        int patched = r1999_patch_unityframework();
        r1999_log("[r1999shell] 延迟 patch=%d\n", patched);
    }

    Class unityClass = fw.principalClass;
    if (unityClass == Nil) {
        unityClass = NSClassFromString(@"UnityFramework");
    }
    if (unityClass == Nil) {
        r1999_log("[r1999shell] 找不到 UnityFramework 类\n");
        return 11;
    }

    id instance = ((id (*)(id, SEL))objc_msgSend)(unityClass,
                                                 sel_registerName("getInstance"));
    if (instance == nil) {
        r1999_log("[r1999shell] getInstance 返回 nil\n");
        return 12;
    }

    id appController = ((id (*)(id, SEL))objc_msgSend)(instance,
                                                     sel_registerName("appController"));
    if (appController == nil) {
        ((void (*)(id, SEL, const struct mach_header *))objc_msgSend)(
            instance,
            sel_registerName("setExecuteHeader:"),
            (const struct mach_header *)&_mh_execute_header);
    }

    r1999_log("[r1999shell] 移交控制权给 UnityFramework\n");
    ((void (*)(id, SEL, int, char **))objc_msgSend)(
        instance,
        sel_registerName("runUIApplicationMainWithArgc:argv:"),
        argc,
        argv);

    return 0;
}

/* ================================ main ================================ */

int r1999_main(int argc, char **argv, char **envp, char **apple)
{
    (void)envp;
    (void)apple;

    @autoreleasepool {
        r1999_log_open();
        r1999_log("[r1999shell] === 启动 ===\n");

        r1999_load_config();
        if (gConfig.enableMetalHUD) {
            setenv("MTL_HUD_ENABLED", "1", 1);
            r1999_log("[r1999shell] 已启用 Metal Performance HUD (MTL_HUD_ENABLED=1)\n");
        }
        r1999_ensure_playtools();
        r1999_hook_background_session();
        r1999_hook_displaylink();

        int patched = r1999_patch_unityframework();
        r1999_log("[r1999shell] 预扫描 patch=%d\n", patched);

        int rc = r1999_run_unity(argc, argv, patched != 0);
        if (gLogFile != NULL) {
            fclose(gLogFile);
            gLogFile = NULL;
        }
        return rc;
    }
}
