#!/usr/bin/env bash
set -e
ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ ! -d "$ROOT_DIR/src" ]; then
    echo "==> Preuzimanje izvornog OpenCiv2 koda..."
    TMP_UP=$(mktemp -d)
    gh repo clone openciv2/openciv2 "$TMP_UP" -- --depth 1
    rsync -a --exclude='.git' "$TMP_UP/" "$ROOT_DIR/"
    rm -rf "$TMP_UP"
fi

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
SDL_DIR="$ROOT_DIR/third_party/SDL"
BUILD_DIR="$ROOT_DIR/build-ios"

echo "==> 1. Upisivanje proverenog OpenCiv2SceneDelegate.m..."
cat << 'EOF' > "$ROOT_DIR/ios/OpenCiv2SceneDelegate.m"
#import <UIKit/UIKit.h>

extern UIWindow *g_sdl_uikit_window;

void ios_attach_sdl_windows(void) {
    UIWindowScene *scene = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]]) {
            scene = (UIWindowScene *)s;
            break;
        }
    }
    if (!scene) return;
    CGRect sb = scene.coordinateSpace.bounds;
    if (sb.size.width < 100 || sb.size.height < 100) {
        sb = [UIScreen mainScreen].bounds;
    }
    CGFloat lw = MAX(sb.size.width, sb.size.height);
    CGFloat lh = MIN(sb.size.width, sb.size.height);
    CGRect full = CGRectMake(0, 0, lw, lh);

    NSMutableArray<UIWindow *> *candidates = [NSMutableArray arrayWithArray:[UIApplication sharedApplication].windows];
    if (g_sdl_uikit_window && ![candidates containsObject:g_sdl_uikit_window]) {
        [candidates addObject:g_sdl_uikit_window];
    }
    for (UIWindow *win in candidates) {
        NSString *cls = NSStringFromClass([win class]);
        if ([cls containsString:@"SDL"]) {
            if (win.windowScene != scene) {
                win.windowScene = scene;
            }
            if (lw > 100 && lh > 100) {
                win.frame = full;
                if (win.rootViewController && win.rootViewController.view) {
                    win.rootViewController.view.frame = full;
                    for (UIView *sub in win.rootViewController.view.subviews) {
                        sub.frame = full;
                        for (CALayer *ly in sub.layer.sublayers) {
                            ly.frame = full;
                        }
                    }
                }
            }
            [win makeKeyAndVisible];
        }
    }
}

@interface OpenCiv2SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation OpenCiv2SceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardWillShowNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        dispatch_async(dispatch_get_main_queue(), ^{ ios_attach_sdl_windows(); });
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardDidShowNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        ios_attach_sdl_windows();
    }];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardDidHideNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        ios_attach_sdl_windows();
    }];
    ios_attach_sdl_windows();
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    ios_attach_sdl_windows();
    __block int tries = 0;
    [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer * _Nonnull t) {
        ios_attach_sdl_windows();
        if (++tries >= 30) [t invalidate];
    }];
}

@end
EOF

echo "==> 1b. Sakrivanje status bara u Info.plist..."
python3 - "$ROOT_DIR/ios/Info.plist" << 'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
t = "<key>UIStatusBarHidden</key>\n    <true/>"
r = t + "\n    <key>UIViewControllerBasedStatusBarAppearance</key>\n    <false/>"
if "UIViewControllerBasedStatusBarAppearance" not in s and t in s:
    open(p, "w").write(s.replace(t, r, 1))
PYEOF

echo "==> 2. Provera i primena SDL2 UIWindowScene zakrpe..."
python3 - "$SDL_DIR/src/video/uikit/SDL_uikitwindow.m" << 'EOF'
import sys
p = sys.argv[1]
s = open(p).read()
fn_sig = "int UIKit_CreateWindow("
if "UIWindow *g_sdl_uikit_window" not in s:
    assert fn_sig in s, "Function signature not found in SDL_uikitwindow.m"
    s = s.replace(fn_sig, "UIWindow *g_sdl_uikit_window = nil;\n" + fn_sig, 1)
target = "uiwindow = [[SDL_uikitwindow alloc] initWithFrame:data.uiscreen.bounds];"
patch = target + """
    g_sdl_uikit_window = uiwindow;
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                uiwindow.windowScene = (UIWindowScene *)scene;
                [uiwindow makeKeyAndVisible];
                fprintf(stderr, "SDL_uikitwindow: attached & visible uiwindow %p on scene %p\\n",
                        (__bridge void*)uiwindow, (__bridge void*)scene);
                break;
            }
        }
    }"""
if "SDL_uikitwindow: attached & visible" not in s:
    assert target in s, "Target string not found in SDL_uikitwindow.m"
    open(p, "w").write(s.replace(target, patch, 1))
EOF

python3 - "$SDL_DIR/src/video/uikit/SDL_uikitviewcontroller.m" << 'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
old1 = "[self setKeyboardHeight:(int)kbrect.size.height];"
new1 = "[self setKeyboardHeight:0]; /* prevent screen jump on keyboard show */"
if new1 not in s:
    assert old1 in s, "Target 1 not found in SDL_uikitviewcontroller.m"
    s = s.replace(old1, new1, 1)

old2 = "- (void)updateKeyboard\n{"
new2 = "- (void)updateKeyboard\n{\n    return; /* keep fullscreen frame locked */"
if new2 not in s:
    assert old2 in s, "Target 2 not found in SDL_uikitviewcontroller.m"
    s = s.replace(old2, new2, 1)

open(p, "w").write(s)
PYEOF

echo "==> 2b. Ukljucivanje Civ2 trake menija na vrhu ekrana (plat_native_menu = 0)..."
python3 - "$ROOT_DIR/src/platform/main.c" << 'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
old = "window_open = plat_native_menu = 1;"
new = """window_open = plat_native_menu = 1;
#ifdef __IPHONE_OS_VERSION_MIN_REQUIRED
            plat_native_menu = 0;
#endif"""
if "plat_native_menu = 0;" not in s:
    assert old in s, "Target string not found in src/platform/main.c"
    open(p, "w").write(s.replace(old, new, 1))
PYEOF

echo "==> 2c. Upisivanje Civ2 grupisanih mermernih menija i iPad touch kontrola..."
cat << 'TEOF' > "$ROOT_DIR/src/host/ios_touch.h"
#ifndef IOS_TOUCH_H
#define IOS_TOUCH_H

#include <math.h>
#include <string.h>

#ifndef VK_F2
#define VK_F2 0x71
#define VK_F3 0x72
#define VK_F4 0x73
#define VK_F5 0x74
#define VK_F6 0x75
#define VK_F7 0x76
#define VK_F8 0x77
#define VK_F9 0x78
#define VK_F10 0x79
#define VK_F11 0x7A
#define VK_F12 0x7B
#endif
#ifndef VK_F2
#define VK_F2 0x71
#define VK_F3 0x72
#define VK_F4 0x73
#define VK_F5 0x74
#define VK_F6 0x75
#define VK_F7 0x76
#define VK_F8 0x77
#define VK_F9 0x78
#define VK_F10 0x79
#define VK_F11 0x7A
#define VK_F12 0x7B
#endif
#define IOS_BAR_H 30
#define IOS_BAR_BTN_COUNT 8
#define IOS_DROP_W 154
#define IOS_DROP_ITEM_H 28
#define IOS_MAX_QUEUED_EVENTS 64

static HostEvent ios_ev_queue[IOS_MAX_QUEUED_EVENTS];
static int ios_ev_head = 0, ios_ev_tail = 0;

static void ios_push_event(int type, int x, int y, int btn, int vk) {
    int next = (ios_ev_tail + 1) % IOS_MAX_QUEUED_EVENTS;
    if (next == ios_ev_head) return;
    ios_ev_queue[ios_ev_tail].type = type;
    ios_ev_queue[ios_ev_tail].x = x;
    ios_ev_queue[ios_ev_tail].y = y;
    ios_ev_queue[ios_ev_tail].button = btn;
    ios_ev_queue[ios_ev_tail].vk = vk;
    ios_ev_tail = next;
}

static int ios_single_active = 0, ios_single_moved = 0, ios_single_held_down = 0;
static Uint32 ios_single_start_ms = 0;
static float ios_single_start_x = 0, ios_single_start_y = 0;
static int ios_multi_active = 0;

static int ios_map_y(int y) {
    int sh = screen_h > IOS_BAR_H ? screen_h : 820;
    if (y <= IOS_BAR_H) return 0;
    return ((y - IOS_BAR_H) * sh) / (sh - IOS_BAR_H);
}

static int ios_pop_event(HostEvent *e) {
    if (ios_single_active && !ios_single_held_down && !ios_multi_active &&
        (SDL_GetTicks() - ios_single_start_ms) >= 75) {
        ios_single_held_down = 1;
        int sx = (int)ios_single_start_x, sy = ios_map_y((int)ios_single_start_y);
        ios_push_event(HOST_EV_MOTION, sx, sy, 0, 0);
        ios_push_event(HOST_EV_BUTTONDOWN, sx, sy, 1, 0);
    }
    if (ios_ev_head == ios_ev_tail) return 0;
    *e = ios_ev_queue[ios_ev_head];
    ios_ev_head = (ios_ev_head + 1) % IOS_MAX_QUEUED_EVENTS;
    return 1;
}

typedef struct {
    const char *label;
    int vk;
    int mod; /* 0 = none, 1 = Shift, 2 = Ctrl, 3 = Open Group */
    unsigned short icon[10];
} IosBarBtn;

static const IosBarBtn ios_bar_btns[IOS_BAR_BTN_COUNT] = {
    { "GAME",    0,         3, { 0x000,0x1FE,0x1FE,0x000,0x1FE,0x1FE,0x000,0x1FE,0x1FE,0x000 } },
    { "BUILD",   1,         3, { 0x030,0x078,0x0FC,0x1FE,0x0FC,0x0CC,0x0CC,0x0FC,0x0FC,0x1FE } },
    { "ARMY",    2,         3, { 0x1FE,0x1FE,0x1FE,0x1FE,0x1FE,0x0FC,0x0FC,0x078,0x030,0x030 } },
    { "KINGDOM", 3,         3, { 0x030,0x0FC,0x1FE,0x0DB,0x0DB,0x0DB,0x0DB,0x0DB,0x1FE,0x1FE } },
    { "WORLD",   4,         3, { 0x078,0x1FE,0x1B6,0x1FE,0x1B6,0x1FE,0x1B6,0x1FE,0x078,0x000 } },
    { "WAIT",    'W',       0, { 0x1FE,0x0FC,0x078,0x030,0x030,0x030,0x078,0x0FC,0x1FE,0x1FE } },
    { "SKIP",    VK_SPACE,  0, { 0x186,0x1C6,0x1E6,0x1F6,0x1FE,0x1F6,0x1E6,0x1C6,0x186,0x000 } },
    { "TURN",    VK_RETURN, 0, { 0x003,0x007,0x00E,0x01C,0x1B8,0x1F0,0x0E0,0x040,0x000,0x000 } },
};

static const IosBarBtn ios_grp0[] = { /* GAME */
    { "SAVE",     'S', 2, { 0x1FE,0x192,0x192,0x1FE,0x1FE,0x102,0x17E,0x17E,0x1FE,0x000 } },
    { "LOAD",     'L', 2, { 0x030,0x078,0x0FC,0x030,0x030,0x102,0x102,0x1FE,0x1FE,0x000 } },
    { "OPTIONS",  'O', 2, { 0x078,0x0FC,0x186,0x1B6,0x1B6,0x186,0x0FC,0x078,0x000,0x000 } },
    { "GRAPHICS", 'P', 2, { 0x1FE,0x102,0x132,0x17A,0x1CE,0x186,0x102,0x1FE,0x000,0x000 } },
    { "QUIT",     'Q', 2, { 0x186,0x0CC,0x078,0x030,0x078,0x0CC,0x186,0x000,0x000,0x000 } },
};

static const IosBarBtn ios_grp1[] = { /* BUILD */
    { "CITY",  'B', 0, { 0x030,0x078,0x0FC,0x1FE,0x0FC,0x0CC,0x0CC,0x0FC,0x0FC,0x1FE } },
    { "ROAD",  'R', 0, { 0x018,0x018,0x03C,0x03C,0x066,0x066,0x0C3,0x0C3,0x181,0x181 } },
    { "IRRIG", 'I', 0, { 0x030,0x030,0x078,0x078,0x0FC,0x1FE,0x1FE,0x1FE,0x0FC,0x078 } },
    { "MINE",  'M', 0, { 0x078,0x1FE,0x387,0x030,0x030,0x030,0x030,0x030,0x030,0x030 } },
    { "AUTO",  'K', 0, { 0x030,0x078,0x030,0x1FE,0x078,0x078,0x0CC,0x0CC,0x186,0x186 } },
    { "CLEAN", 'P', 0, { 0x018,0x03C,0x07E,0x018,0x018,0x0FF,0x1FF,0x1FF,0x1FF,0x000 } },
};

static const IosBarBtn ios_grp2[] = { /* ARMY */
    { "FORTIFY", 'F', 0, { 0x1FE,0x1FE,0x1FE,0x1FE,0x1FE,0x0FC,0x0FC,0x078,0x030,0x030 } },
    { "SENTRY",  'S', 0, { 0x078,0x0FC,0x0CC,0x0FC,0x078,0x078,0x078,0x0FC,0x0FC,0x1FE } },
    { "UNLOAD",  'U', 0, { 0x030,0x030,0x030,0x0FC,0x078,0x030,0x102,0x1FE,0x0FC,0x000 } },
    { "PILLAGE", 'P', 1, { 0x030,0x078,0x0FC,0x1FE,0x1CE,0x186,0x0CC,0x078,0x030,0x000 } },
    { "DISBAND", 'D', 1, { 0x186,0x0CC,0x078,0x030,0x078,0x0CC,0x186,0x000,0x000,0x000 } },
};

static const IosBarBtn ios_grp3[] = { /* KINGDOM */
    { "TAX",     'T',   1, { 0x078,0x0FC,0x186,0x1B6,0x1B6,0x1B6,0x186,0x0FC,0x078,0x000 } },
    { "REVOLT",  'R',   1, { 0x030,0x078,0x030,0x030,0x1FE,0x030,0x030,0x078,0x0FC,0x000 } },
    { "CITIES",  VK_F1, 0, { 0x030,0x0FC,0x1FE,0x0DB,0x0DB,0x0DB,0x0DB,0x0DB,0x1FE,0x1FE } },
    { "DEFENSE", VK_F2, 0, { 0x1FE,0x1FE,0x1FE,0x0FC,0x0FC,0x078,0x030,0x030,0x000,0x000 } },
    { "TRADE",   VK_F5, 0, { 0x018,0x03C,0x07E,0x018,0x018,0x018,0x07E,0x03C,0x018,0x000 } },
};

static const IosBarBtn ios_grp4[] = { /* WORLD */
    { "FOREIGN", VK_F3,  0, { 0x0CC,0x1FE,0x1FE,0x0CC,0x000,0x0CC,0x1FE,0x1FE,0x0CC,0x000 } },
    { "SCIENCE", VK_F6,  0, { 0x078,0x030,0x030,0x078,0x0FC,0x1FE,0x1FE,0x1FE,0x000,0x000 } },
    { "WONDERS", VK_F7,  0, { 0x030,0x030,0x078,0x078,0x0FC,0x0FC,0x1FE,0x1FE,0x000,0x000 } },
    { "TOP 5",   VK_F8,  0, { 0x030,0x030,0x1FE,0x0FC,0x078,0x0FC,0x1CE,0x102,0x000,0x000 } },
    { "DEMOGR",  VK_F11, 0, { 0x006,0x006,0x036,0x036,0x1B6,0x1B6,0x1B6,0x1FE,0x000,0x000 } },
};

static const IosBarBtn *ios_get_group(int grp, int *count) {
    switch (grp) {
        case 0: *count = 5; return ios_grp0;
        case 1: *count = 6; return ios_grp1;
        case 2: *count = 5; return ios_grp2;
        case 3: *count = 5; return ios_grp3;
        case 4: *count = 5; return ios_grp4;
        default: *count = 0; return NULL;
    }
}

static int ios_bar_pressed_idx = -1;
static Uint32 ios_bar_pressed_until = 0;
static int ios_bar_touch_active = 0;
static int ios_open_group = -1;

static void ios_send_key_mod(int vk, int mod) {
    int mod_vk = (mod == 1) ? VK_LSHIFT : (mod == 2 ? VK_LCONTROL : 0);
    if (mod_vk) ios_push_event(HOST_EV_KEYDOWN, 0, 0, 0, mod_vk);
    ios_push_event(HOST_EV_KEYDOWN, 0, 0, 0, vk);
    ios_push_event(HOST_EV_KEYUP,   0, 0, 0, vk);
    if (mod_vk) ios_push_event(HOST_EV_KEYUP,   0, 0, 0, mod_vk);
}

static void ios_bar_trigger(int idx) {
    if (idx < 0 || idx >= IOS_BAR_BTN_COUNT) return;
    ios_bar_pressed_idx = idx;
    ios_bar_pressed_until = SDL_GetTicks() + 150;
    const IosBarBtn *b = &ios_bar_btns[idx];
    if (b->mod == 3) {
        ios_open_group = (ios_open_group == b->vk) ? -1 : b->vk;
        return;
    }
    ios_open_group = -1;
    ios_send_key_mod(b->vk, b->mod);
}

static unsigned char ios_glyph5x7(char c, int row) {
    switch (c) {
        case 'A': { static const unsigned char g[7]={0x0E,0x11,0x11,0x1F,0x11,0x11,0x11}; return g[row]; }
        case 'B': { static const unsigned char g[7]={0x1E,0x11,0x11,0x1E,0x11,0x11,0x1E}; return g[row]; }
        case 'C': { static const unsigned char g[7]={0x0E,0x11,0x10,0x10,0x10,0x11,0x0E}; return g[row]; }
        case 'D': { static const unsigned char g[7]={0x1C,0x12,0x11,0x11,0x11,0x12,0x1C}; return g[row]; }
        case 'E': { static const unsigned char g[7]={0x1F,0x10,0x10,0x1E,0x10,0x10,0x1F}; return g[row]; }
        case 'F': { static const unsigned char g[7]={0x1F,0x10,0x10,0x1E,0x10,0x10,0x10}; return g[row]; }
        case 'G': { static const unsigned char g[7]={0x0E,0x11,0x10,0x17,0x11,0x11,0x0F}; return g[row]; }
        case 'H': { static const unsigned char g[7]={0x11,0x11,0x11,0x1F,0x11,0x11,0x11}; return g[row]; }
        case 'I': { static const unsigned char g[7]={0x1F,0x04,0x04,0x04,0x04,0x04,0x1F}; return g[row]; }
        case 'K': { static const unsigned char g[7]={0x11,0x12,0x14,0x18,0x14,0x12,0x11}; return g[row]; }
        case 'L': { static const unsigned char g[7]={0x10,0x10,0x10,0x10,0x10,0x10,0x1F}; return g[row]; }
        case 'M': { static const unsigned char g[7]={0x11,0x1B,0x15,0x15,0x11,0x11,0x11}; return g[row]; }
        case 'N': { static const unsigned char g[7]={0x11,0x19,0x15,0x13,0x11,0x11,0x11}; return g[row]; }
        case 'O': { static const unsigned char g[7]={0x0E,0x11,0x11,0x11,0x11,0x11,0x0E}; return g[row]; }
        case 'P': { static const unsigned char g[7]={0x1E,0x11,0x11,0x1E,0x10,0x10,0x10}; return g[row]; }
        case 'Q': { static const unsigned char g[7]={0x0E,0x11,0x11,0x11,0x15,0x12,0x0D}; return g[row]; }
        case 'R': { static const unsigned char g[7]={0x1E,0x11,0x11,0x1E,0x14,0x12,0x11}; return g[row]; }
        case 'S': { static const unsigned char g[7]={0x0F,0x10,0x10,0x0E,0x01,0x01,0x1E}; return g[row]; }
        case 'T': { static const unsigned char g[7]={0x1F,0x04,0x04,0x04,0x04,0x04,0x04}; return g[row]; }
        case 'U': { static const unsigned char g[7]={0x11,0x11,0x11,0x11,0x11,0x11,0x0E}; return g[row]; }
        case 'V': { static const unsigned char g[7]={0x11,0x11,0x11,0x11,0x11,0x0A,0x04}; return g[row]; }
        case 'W': { static const unsigned char g[7]={0x11,0x11,0x11,0x15,0x15,0x15,0x0A}; return g[row]; }
        case 'X': { static const unsigned char g[7]={0x11,0x11,0x0A,0x04,0x0A,0x11,0x11}; return g[row]; }
        case 'Y': { static const unsigned char g[7]={0x11,0x11,0x0A,0x04,0x04,0x04,0x04}; return g[row]; }
        case '5': { static const unsigned char g[7]={0x1F,0x10,0x1E,0x01,0x01,0x11,0x0E}; return g[row]; }
        default: return 0;
    }
}

static void ios_fill_marble(Uint32 *px, int stride, int w, int h) {
    for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
            unsigned int hash = (unsigned int)(x * 374761393u + y * 668265263u);
            hash = (hash ^ (hash >> 13)) * 1274126177u;
            int grain = (int)((hash >> 24) & 0x1F) - 16;
            int vein = ((x + y * 2) % 19 == 0) ? -10 : (((x * 3 - y) % 23 == 0) ? 10 : 0);
            int v = 166 + (grain / 2) + vein;
            if (v < 132) v = 132;
            if (v > 198) v = 198;
            px[y * stride + x] = 0xFF000000u | ((Uint32)v << 16) | ((Uint32)v << 8) | (Uint32)v;
        }
    }
}

static void ios_draw_stone_btn(Uint32 *px, int stride, int bx0, int by0, int bx1, int by1, const IosBarBtn *b, int pressed, int left_align) {
    Uint32 hi = pressed ? 0xFF424242u : 0xFFEAEAEAu;
    Uint32 lo = pressed ? 0xFFEAEAEAu : 0xFF424242u;
    Uint32 mid = pressed ? 0xFF6A6A6Au : 0xFF7C7C7Cu;
    if (pressed) {
        for (int y = by0 + 1; y < by1; y++)
            for (int x = bx0 + 1; x < bx1; x++)
                px[y * stride + x] = 0xFF8C8C8Cu;
    }
    for (int x = bx0; x <= bx1; x++) {
        px[by0 * stride + x] = hi;
        px[by1 * stride + x] = lo;
        if (x > bx0 && x < bx1) px[(by1 - 1) * stride + x] = mid;
    }
    for (int y = by0; y <= by1; y++) {
        px[y * stride + bx0] = hi;
        px[y * stride + bx1] = lo;
        if (y > by0 && y < by1) px[y * stride + (bx1 - 1)] = mid;
    }
    int len = (int)strlen(b->label);
    int total_w = 10 + 5 + len * 6;
    int sx = left_align ? (bx0 + 12 + (pressed ? 1 : 0)) : (bx0 + ((bx1 - bx0 + 1) - total_w) / 2 + (pressed ? 1 : 0));
    int iy = by0 + ((by1 - by0 + 1) - 10) / 2 + (pressed ? 1 : 0);
    for (int r = 0; r < 10; r++) {
        unsigned short row = b->icon[r];
        for (int c = 0; c < 10; c++) {
            if (row & (1 << (9 - c))) {
                int xx = sx + c, yy = iy + r;
                if (xx + 1 <= bx1 && yy + 1 <= by1) px[(yy + 1) * stride + (xx + 1)] = 0xFFDCDCDCu;
                px[yy * stride + xx] = 0xFF181818u;
            }
        }
    }
    int tx = sx + 15;
    int ty = by0 + ((by1 - by0 + 1) - 7) / 2 + (pressed ? 1 : 0);
    for (int ch = 0; ch < len; ch++) {
        for (int r = 0; r < 7; r++) {
            unsigned char gr = ios_glyph5x7(b->label[ch], r);
            for (int c = 0; c < 5; c++) {
                if (gr & (1 << (4 - c))) {
                    int xx = tx + ch * 6 + c, yy = ty + r;
                    if (xx + 1 <= bx1 && yy + 1 <= by1) px[(yy + 1) * stride + (xx + 1)] = 0xFFDCDCDCu;
                    px[yy * stride + xx] = 0xFF161616u;
                }
            }
        }
    }
}

static void ios_draw_marble_bar(SDL_Renderer *ren, int w) {
    static SDL_Texture *bar_tex = NULL, *drop_tex = NULL;
    static int tex_w = 0, last_pressed = -2, last_group = -2, drop_grp = -2;
    if (!ren || w <= 0) return;
    int cur_pressed = (ios_bar_pressed_idx >= 0 && SDL_GetTicks() < ios_bar_pressed_until) ? ios_bar_pressed_idx : -1;
    if (ios_open_group >= 0 && cur_pressed < 0) cur_pressed = ios_open_group;
    if (!bar_tex || tex_w != w) {
        if (bar_tex) SDL_DestroyTexture(bar_tex);
        bar_tex = SDL_CreateTexture(ren, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, w, IOS_BAR_H);
        tex_w = w; last_pressed = -2;
    }
    if (bar_tex && (cur_pressed != last_pressed || ios_open_group != last_group)) {
        last_pressed = cur_pressed; last_group = ios_open_group;
        void *pixels = NULL; int pitch = 0;
        if (SDL_LockTexture(bar_tex, NULL, &pixels, &pitch) == 0) {
            Uint32 *px = (Uint32 *)pixels; int stride = pitch / 4;
            ios_fill_marble(px, stride, w, IOS_BAR_H);
            for (int x = 0; x < w; x++) {
                px[0 * stride + x] = 0xFFE8E8E8u;
                px[(IOS_BAR_H - 1) * stride + x] = 0xFF3E3E3Eu;
                px[(IOS_BAR_H - 2) * stride + x] = 0xFF686868u;
            }
            for (int i = 0; i < IOS_BAR_BTN_COUNT; i++) {
                int bx0 = (i * w) / IOS_BAR_BTN_COUNT + 2;
                int bx1 = ((i + 1) * w) / IOS_BAR_BTN_COUNT - 2;
                ios_draw_stone_btn(px, stride, bx0, 3, bx1, IOS_BAR_H - 4, &ios_bar_btns[i], i == cur_pressed, 0);
            }
            SDL_UnlockTexture(bar_tex);
        }
    }
    if (bar_tex) {
        SDL_Rect dst = { 0, 0, w, IOS_BAR_H };
        SDL_RenderCopy(ren, bar_tex, NULL, &dst);
    }
    if (ios_open_group >= 0) {
        int dcount = 0;
        const IosBarBtn *items = ios_get_group(ios_open_group, &dcount);
        if (items && dcount > 0) {
            int dh = dcount * IOS_DROP_ITEM_H + 6;
            if (!drop_tex || drop_grp != ios_open_group) {
                if (drop_tex) SDL_DestroyTexture(drop_tex);
                drop_tex = SDL_CreateTexture(ren, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, IOS_DROP_W, dh);
                drop_grp = ios_open_group;
                void *pixels = NULL; int pitch = 0;
                if (drop_tex && SDL_LockTexture(drop_tex, NULL, &pixels, &pitch) == 0) {
                    Uint32 *px = (Uint32 *)pixels; int stride = pitch / 4;
                    ios_fill_marble(px, stride, IOS_DROP_W, dh);
                    for (int x = 0; x < IOS_DROP_W; x++) {
                        px[0 * stride + x] = 0xFFEAEAEAu;
                        px[(dh - 1) * stride + x] = 0xFF3A3A3Au;
                    }
                    for (int y = 0; y < dh; y++) {
                        px[y * stride + 0] = 0xFFEAEAEAu;
                        px[y * stride + (IOS_DROP_W - 1)] = 0xFF3A3A3Au;
                    }
                    for (int i = 0; i < dcount; i++) {
                        int y0 = 3 + i * IOS_DROP_ITEM_H;
                        ios_draw_stone_btn(px, stride, 4, y0, IOS_DROP_W - 5, y0 + IOS_DROP_ITEM_H - 3, &items[i], 0, 1);
                    }
                    SDL_UnlockTexture(drop_tex);
                }
            }
            int dx = (ios_open_group * w) / IOS_BAR_BTN_COUNT + 2;
            if (drop_tex) {
                SDL_Rect ddst = { dx, IOS_BAR_H, IOS_DROP_W, dh };
                SDL_RenderCopy(ren, drop_tex, NULL, &ddst);
            }
        }
    }
}

typedef struct { int active; SDL_FingerID id; float x, y; } IosFinger;
static IosFinger ios_fingers[8];
static int ios_multi_max_fingers = 0, ios_multi_moved = 0;
static Uint32 ios_multi_start_ms = 0;
static float ios_prev_cx = 0, ios_prev_cy = 0;
static float ios_swipe_accum_x = 0, ios_pinch_accum = 0, ios_prev_dist = 0;
static Uint32 ios_last_tap_ms = 0;
static float ios_last_tap_x = -999.0f, ios_last_tap_y = -999.0f;

static int ios_active_finger_count(void) {
    int c = 0;
    for (int i = 0; i < 8; i++) if (ios_fingers[i].active) c++;
    return c;
}

static void ios_fire_click(int x, int y, int btn) {
    int my = ios_map_y(y);
    ios_push_event(HOST_EV_MOTION, x, my, 0, 0);
    ios_push_event(HOST_EV_BUTTONDOWN, x, my, btn, 0);
    ios_push_event(HOST_EV_BUTTONUP, x, my, btn, 0);
}

static void ios_fire_double_click(int x, int y) {
    int my = ios_map_y(y);
    ios_push_event(HOST_EV_MOTION, x, my, 0, 0);
    ios_push_event(HOST_EV_BUTTONDOWN, x, my, 1, 0);
    ios_push_event(HOST_EV_BUTTONUP, x, my, 1, 0);
    ios_push_event(HOST_EV_BUTTONDOWN, x, my, 1, 0);
    ios_push_event(HOST_EV_BUTTONUP, x, my, 1, 0);
}

static void ios_handle_touch(const SDL_Event *s) {
    int ww = screen_w > 0 ? screen_w : 1180, wh = screen_h > 0 ? screen_h : 820;
    if (window) SDL_GetWindowSize(window, &ww, &wh);
    if (s->type == SDL_FINGERDOWN) {
        float fx = s->tfinger.x * ww, fy = s->tfinger.y * wh;
        if (ios_open_group >= 0) {
            int dcount = 0;
            const IosBarBtn *items = ios_get_group(ios_open_group, &dcount);
            int dh = dcount * IOS_DROP_ITEM_H + 6;
            int dx = (ios_open_group * (ww > 0 ? ww : 1180)) / IOS_BAR_BTN_COUNT + 2;
            ios_bar_touch_active = 1;
            if (items && fx >= dx && fx <= dx + IOS_DROP_W && fy >= IOS_BAR_H && fy < IOS_BAR_H + dh) {
                int di = ((int)fy - IOS_BAR_H - 3) / IOS_DROP_ITEM_H;
                ios_open_group = -1;
                if (di >= 0 && di < dcount) ios_send_key_mod(items[di].vk, items[di].mod);
            } else if (fy < IOS_BAR_H) {
                int idx = ((int)fx * IOS_BAR_BTN_COUNT) / (ww > 0 ? ww : 1180);
                ios_bar_trigger(idx);
            } else {
                ios_open_group = -1;
            }
            return;
        }
        if (fy < IOS_BAR_H) {
            ios_bar_touch_active = 1;
            int idx = ((int)fx * IOS_BAR_BTN_COUNT) / (ww > 0 ? ww : 1180);
            ios_bar_trigger(idx);
            return;
        }
        ios_bar_touch_active = 0;
        for (int i = 0; i < 8; i++) {
            if (!ios_fingers[i].active) {
                ios_fingers[i].active = 1;
                ios_fingers[i].id = s->tfinger.fingerId;
                ios_fingers[i].x = fx;
                ios_fingers[i].y = fy;
                break;
            }
        }
        int cnt = ios_active_finger_count();
        if (cnt > ios_multi_max_fingers) ios_multi_max_fingers = cnt;
        if (cnt == 1) {
            ios_multi_active = 0; ios_multi_max_fingers = 1; ios_multi_moved = 0;
            ios_multi_start_ms = SDL_GetTicks();
            ios_single_active = 1; ios_single_moved = 0; ios_single_held_down = 0;
            ios_single_start_ms = ios_multi_start_ms;
            ios_single_start_x = fx;
            ios_single_start_y = fy;
        } else if (cnt >= 2) {
            if (ios_single_held_down) {
                ios_push_event(HOST_EV_BUTTONUP, (int)fx, ios_map_y((int)fy), 1, 0);
                ios_single_held_down = 0;
            }
            ios_single_active = 0;
            ios_multi_active = 1; ios_multi_moved = 0;
            ios_multi_start_ms = SDL_GetTicks();
            ios_swipe_accum_x = ios_pinch_accum = 0;
            float xs[2], ys[2]; int k = 0;
            for (int i = 0; i < 8 && k < 2; i++)
                if (ios_fingers[i].active) { xs[k] = ios_fingers[i].x; ys[k] = ios_fingers[i].y; k++; }
            if (k == 2) {
                ios_prev_cx = 0.5f * (xs[0] + xs[1]); ios_prev_cy = 0.5f * (ys[0] + ys[1]); ios_prev_dist = hypotf(xs[0] - xs[1], ys[0] - ys[1]);
            }
        }
    } else if (s->type == SDL_FINGERMOTION) {
        if (ios_bar_touch_active) return;
        float fx = s->tfinger.x * ww, fy = s->tfinger.y * wh;
        for (int i = 0; i < 8; i++)
            if (ios_fingers[i].active && ios_fingers[i].id == s->tfinger.fingerId) {
                ios_fingers[i].x = fx; ios_fingers[i].y = fy; break;
            }
        int cnt = ios_active_finger_count();
        if (cnt == 1 && ios_single_active) {
            Uint32 dt = SDL_GetTicks() - ios_single_start_ms;
            if (fabsf(fx - ios_single_start_x) > 14.0f || fabsf(fy - ios_single_start_y) > 14.0f) {
                ios_single_moved = 1;
            }
            if (!ios_single_held_down && (ios_single_moved || dt >= 75)) {
                ios_single_held_down = 1;
                int sx = (int)ios_single_start_x, sy = ios_map_y((int)ios_single_start_y);
                ios_push_event(HOST_EV_MOTION, sx, sy, 0, 0);
                ios_push_event(HOST_EV_BUTTONDOWN, sx, sy, 1, 0);
            }
            if (ios_single_held_down) {
                ios_push_event(HOST_EV_MOTION, (int)fx, ios_map_y((int)fy), 0, 0);
            }
        } else if (cnt >= 2) {
            float xs[2], ys[2]; int k = 0;
            for (int i = 0; i < 8 && k < 2; i++)
                if (ios_fingers[i].active) { xs[k] = ios_fingers[i].x; ys[k] = ios_fingers[i].y; k++; }
            if (k == 2) {
                float cx = 0.5f * (xs[0] + xs[1]), cy = 0.5f * (ys[0] + ys[1]);
                float dcx = cx - ios_prev_cx, dcy = cy - ios_prev_cy;
                float dist = hypotf(xs[0] - xs[1], ys[0] - ys[1]);
                float ddist = dist - ios_prev_dist;
                if (fabsf(ddist) > 10.0f || fabsf(dcx) > 45.0f) ios_multi_moved = 1;
                if (ios_multi_moved) {
                    ios_pinch_accum += ddist;
                    while (ios_pinch_accum >= 42.0f) {
                        ios_pinch_accum -= 42.0f;
                        ios_push_event(HOST_EV_KEYDOWN, 0, 0, 0, 'Z');
                        ios_push_event(HOST_EV_KEYUP, 0, 0, 0, 'Z');
                    }
                    while (ios_pinch_accum <= -42.0f) {
                        ios_pinch_accum += 42.0f;
                        ios_push_event(HOST_EV_KEYDOWN, 0, 0, 0, 'X');
                        ios_push_event(HOST_EV_KEYUP, 0, 0, 0, 'X');
                    }
                    ios_swipe_accum_x += dcx;
                    if (ios_swipe_accum_x >= 95.0f) {
                        ios_swipe_accum_x = 0;
                        ios_push_event(HOST_EV_KEYDOWN, 0, 0, 0, 'W');
                        ios_push_event(HOST_EV_KEYUP, 0, 0, 0, 'W');
                    } else if (ios_swipe_accum_x <= -95.0f) {
                        ios_swipe_accum_x = 0;
                        ios_push_event(HOST_EV_KEYDOWN, 0, 0, 0, VK_SPACE);
                        ios_push_event(HOST_EV_KEYUP, 0, 0, 0, VK_SPACE);
                    }
                }
                ios_prev_cx = cx; ios_prev_cy = cy; ios_prev_dist = dist;
            }
        }
    } else if (s->type == SDL_FINGERUP) {
        float fx = s->tfinger.x * ww, fy = s->tfinger.y * wh;
        if (ios_bar_touch_active) {
            ios_bar_touch_active = 0;
            return;
        }
        for (int i = 0; i < 8; i++)
            if (ios_fingers[i].active && ios_fingers[i].id == s->tfinger.fingerId) { ios_fingers[i].active = 0; break; }
        if (ios_active_finger_count() == 0) {
            Uint32 now = SDL_GetTicks();
            if (ios_single_held_down) {
                ios_push_event(HOST_EV_MOTION, (int)fx, ios_map_y((int)fy), 0, 0);
                ios_push_event(HOST_EV_BUTTONUP, (int)fx, ios_map_y((int)fy), 1, 0);
                ios_single_held_down = 0;
            } else if (!ios_multi_active && ios_single_active && !ios_single_moved) {
                if ((now - ios_last_tap_ms) <= 340 &&
                    fabsf(ios_single_start_x - ios_last_tap_x) <= 28.0f &&
                    fabsf(ios_single_start_y - ios_last_tap_y) <= 28.0f) {
                    ios_last_tap_ms = 0;
                    ios_fire_double_click((int)ios_single_start_x, (int)ios_single_start_y);
                } else {
                    ios_last_tap_ms = now;
                    ios_last_tap_x = ios_single_start_x;
                    ios_last_tap_y = ios_single_start_y;
                    ios_fire_click((int)ios_single_start_x, (int)ios_single_start_y, 1);
                }
            } else if (ios_multi_active && !ios_multi_moved && (now - ios_multi_start_ms) < 650) {
                if (ios_multi_max_fingers == 2) {
                    ios_fire_click((int)ios_prev_cx, (int)ios_prev_cy, 2);
                } else if (ios_multi_max_fingers >= 3) {
                    if (SDL_IsTextInputActive()) SDL_StopTextInput(); else SDL_StartTextInput();
                }
            }
            ios_single_active = ios_single_moved = 0;
            ios_multi_active = ios_multi_max_fingers = ios_multi_moved = 0;
        }
    }
}
#endif
TEOF

python3 - "$ROOT_DIR/src/host/host_sdl.c" << 'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()

old_mb = "if (ios_bar_touch_active || s->button.y < IOS_BAR_H || ios_multi_active || ios_single_held_down || ios_active_finger_count() >= 2) return 0;"
new_mb = "if (s->button.which == SDL_TOUCH_MOUSEID || ios_bar_touch_active || s->button.y < IOS_BAR_H || ios_multi_active || ios_single_held_down || ios_active_finger_count() >= 2) return 0;"
if old_mb in s:
    s = s.replace(old_mb, new_mb, 1)

old_mm = "if (ios_bar_touch_active || s->motion.y < IOS_BAR_H) return 0;"
new_mm = "if (s->motion.which == SDL_TOUCH_MOUSEID || ios_bar_touch_active || s->motion.y < IOS_BAR_H) return 0;"
if old_mm in s:
    s = s.replace(old_mm, new_mm, 1)

open(p, "w").write(s)
PYEOF

echo "==> 3. Kompajliranje SDL2 za iOS..."
rm -f "$SDL_DIR/build-ios/Release-iphoneos/libSDL2.a"
mkdir -p "$SDL_DIR/build-ios"
cmake -S "$SDL_DIR" -B "$SDL_DIR/build-ios" -G Xcode \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0
xcodebuild -project "$SDL_DIR/build-ios/SDL2.xcodeproj" \
  -scheme ALL_BUILD \
  -configuration Release \
  -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO \
  build

echo "==> 4. Generisanje i kompajliranje OpenCiv2 za iOS..."
mkdir -p "$BUILD_DIR"
cmake -S "$ROOT_DIR" -B "$BUILD_DIR" -G Xcode \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0
rm -f "$BUILD_DIR/Release-iphoneos/OpenCiv2.app/OpenCiv2"
xcodebuild -project "$BUILD_DIR/OpenCiv2.xcodeproj" \
  -scheme OpenCiv2 \
  -configuration Release \
  -sdk iphoneos \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

echo "==> 5. Pakovanje OpenCiv2.ipa..."
rm -rf "$BUILD_DIR/OpenCiv2.ipa" "$BUILD_DIR/Payload"
mkdir -p "$BUILD_DIR/Payload"
cp -R "$BUILD_DIR/Release-iphoneos/OpenCiv2.app" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qr OpenCiv2.ipa Payload && rm -rf Payload)

echo "==> Provera binarnog fajla:"
strings "$BUILD_DIR/Release-iphoneos/OpenCiv2.app/OpenCiv2" | grep "SDL_uikitwindow: attached"
ls -lh "$BUILD_DIR/OpenCiv2.ipa"

# === CIV2_FINAL_BRANDING ===
echo "==> Pakovanje Civilization_II_OpenCiv2_iOS.ipa (ikona, game kategorija, identifier)..."
APP_PATH=$(find "$ROOT_DIR/build-ios" -maxdepth 4 -name "*.app" | head -n 1)
ICON_SRC="$ROOT_DIR/icon.png"

if [ -n "$APP_PATH" ] && [ -d "$APP_PATH" ]; then
    if [ -f "$ICON_SRC" ]; then
        sips -z 120 120   "$ICON_SRC" --out "$APP_PATH/AppIcon60x60@2x.png" >/dev/null
        sips -z 152 152   "$ICON_SRC" --out "$APP_PATH/AppIcon76x76@2x~ipad.png" >/dev/null
        sips -z 167 167   "$ICON_SRC" --out "$APP_PATH/AppIcon83.5x83.5@2x~ipad.png" >/dev/null
        sips -z 1024 1024 "$ICON_SRC" --out "$APP_PATH/AppIcon1024x1024.png" >/dev/null
    fi

    python3 - "$APP_PATH/Info.plist" << 'PYEOF'
import plistlib, sys
plist_path = sys.argv[1]
with open(plist_path, "rb") as f:
    pl = plistlib.load(f)

pl["CFBundleDisplayName"] = "Civilization II"
pl["CFBundleName"] = "Civilization II"
pl["CFBundleIdentifier"] = "www.vrkutak.com.civ2"
pl["LSApplicationCategoryType"] = "public.app-category.games"
pl["GCSupportsGameMode"] = True
pl["CFBundleIcons"] = {
    "CFBundlePrimaryIcon": {
        "CFBundleIconFiles": ["AppIcon60x60"],
        "UIPrerenderedIcon": True,
    }
}
pl["CFBundleIcons~ipad"] = {
    "CFBundlePrimaryIcon": {
        "CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76", "AppIcon83.5x83.5"],
        "UIPrerenderedIcon": True,
    }
}

with open(plist_path, "wb") as f:
    plistlib.dump(pl, f)
PYEOF

    PKG_DIR="$ROOT_DIR/build-ios/ipa_stage"
    rm -rf "$PKG_DIR"
    mkdir -p "$PKG_DIR/Payload"
    cp -R "$APP_PATH" "$PKG_DIR/Payload/"
    OUT_IPA="$ROOT_DIR/build-ios/Civilization_II_OpenCiv2_iOS.ipa"
    rm -f "$OUT_IPA"
    (cd "$PKG_DIR" && zip -qry "$OUT_IPA" Payload)
    rm -rf "$PKG_DIR"
    echo "==> GOTOVO! Novi IPA je spreman: $OUT_IPA"
fi
