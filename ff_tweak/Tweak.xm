// language: Logos, file: Tweak.xm
// FF nhẹ tâm — aim assist kéo nhẹ, không lock. Swipe mới kích.
// Credit: ux9b

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <math.h>
#import <string.h>

static const char *kDylibName = "FFNheTam.dylib";

static struct {
    bool  aim_enabled;
    float aim_strength;
    float aim_fov_px;
    float head_offset_ratio;
    float swipe_threshold_px;
    int   swipe_min_frames;
    bool  swiping;
    int   swipe_frames;
    CGPoint last_touch;
    CFTimeInterval last_time;
} g_cfg = {
    true, 0.22f, 140.0f, 0.10f, 12.0f, 3, false, 0, {0, 0}, 0
};

%hookf(const char*, _dyld_get_image_name, uint32_t idx) {
    const char* n = %orig(idx);
    if (n && strstr(n, kDylibName)) return "";
    return n;
}

static void touch_update(UITouch* t, UIWindow* window) {
    CGPoint p = [t locationInView:window];
    CFTimeInterval now = CACurrentMediaTime();
    if (g_cfg.last_time > 0) {
        CGFloat dx = p.x - g_cfg.last_touch.x;
        CGFloat dy = p.y - g_cfg.last_touch.y;
        CGFloat d = sqrt(dx*dx + dy*dy);
        g_cfg.swiping = (d >= g_cfg.swipe_threshold_px);
        if (g_cfg.swiping) g_cfg.swipe_frames++;
        else g_cfg.swipe_frames = 0;
    }
    g_cfg.last_touch = p;
    g_cfg.last_time = now;
}

static CGPoint touch_adjust(CGPoint p, UIWindow* window) {
    if (!g_cfg.aim_enabled) return p;
    if (!g_cfg.swiping || g_cfg.swipe_frames < g_cfg.swipe_min_frames) return p;
    CGSize sz = window.bounds.size;
    CGPoint center = CGPointMake(sz.width * 0.5, sz.height * 0.5);
    CGPoint head = CGPointMake(center.x, center.y - sz.height * g_cfg.head_offset_ratio);
    CGFloat dx = head.x - p.x;
    CGFloat dy = head.y - p.y;
    CGFloat dist = sqrt(dx*dx + dy*dy);
    if (dist > g_cfg.aim_fov_px) return p;
    return CGPointMake(p.x + dx * g_cfg.aim_strength,
                       p.y + dy * g_cfg.aim_strength);
}

%hook UIWindow
- (void)sendEvent:(UIEvent*)event {
    if (event.type == UIEventTypeTouches) {
        for (UITouch* t in [event allTouches]) {
            if (t.phase == UITouchPhaseBegan || t.phase == UITouchPhaseMoved) {
                touch_update(t, self);
            }
        }
    }
    %orig;
}
%end

%hook UITouch
- (CGPoint)locationInView:(UIView*)view {
    CGPoint orig = %orig;
    if (!g_cfg.aim_enabled) return orig;
    UIWindow* win = view ? view.window : [UIApplication sharedApplication].keyWindow;
    if (!win) return orig;
    return touch_adjust(orig, win);
}
%end

%ctor {
    NSLog(@"[FFNheTam] loaded — ux9b | strength=%.2f fov=%.0f",
          g_cfg.aim_strength, g_cfg.aim_fov_px);
}
