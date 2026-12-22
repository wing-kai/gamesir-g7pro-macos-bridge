// ==========================================================================
// [G7Pro mod] GameSir G7 Pro → 伪造 Xbox GCController 桥接
// 追加到 PlayLoader.m 末尾。构造器自动运行，无需改 Swift/pbxproj。
// IOKit(读HID) 在 iOS SDK 不存在 → 运行时 dlopen 加载 macOS IOKit。
// GameController 私有 API 用 objc_msgSend 调用（已在 gcfake/g7fake 实测）。
// ==========================================================================
#import <GameController/GameController.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

// ── IOKit HID 运行时符号（iOS SDK 无头文件，自行声明 + dlsym）──
typedef struct __IOHIDManager *IOHIDManagerRef;
typedef struct __IOHIDValue   *IOHIDValueRef;
typedef struct __IOHIDElement *IOHIDElementRef;
typedef void (*G7_IOHIDValueCallback)(void *ctx, int result, void *sender, IOHIDValueRef value);

static IOHIDManagerRef (*g7_IOHIDManagerCreate)(CFAllocatorRef, uint32_t);
static void (*g7_IOHIDManagerSetDeviceMatching)(IOHIDManagerRef, CFDictionaryRef);
static void (*g7_IOHIDManagerRegisterInputValueCallback)(IOHIDManagerRef, G7_IOHIDValueCallback, void*);
static void (*g7_IOHIDManagerScheduleWithRunLoop)(IOHIDManagerRef, CFRunLoopRef, CFStringRef);
static int  (*g7_IOHIDManagerOpen)(IOHIDManagerRef, uint32_t);
static IOHIDElementRef (*g7_IOHIDValueGetElement)(IOHIDValueRef);
static CFIndex (*g7_IOHIDValueGetIntegerValue)(IOHIDValueRef);
static uint32_t (*g7_IOHIDElementGetUsagePage)(IOHIDElementRef);
static uint32_t (*g7_IOHIDElementGetUsage)(IOHIDElementRef);
static uint32_t (*g7_IOHIDElementGetReportID)(IOHIDElementRef);

static BOOL g7_loadIOKit(void) {
    void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (!h) h = dlopen("IOKit.framework/IOKit", RTLD_NOW);
    if (!h) { NSLog(@"[G7Pro] dlopen IOKit 失败: %s", dlerror()); return NO; }
    #define L(sym) g7_##sym = dlsym(h, #sym); if(!g7_##sym){NSLog(@"[G7Pro] 缺符号 %s", #sym); return NO;}
    L(IOHIDManagerCreate); L(IOHIDManagerSetDeviceMatching);
    L(IOHIDManagerRegisterInputValueCallback); L(IOHIDManagerScheduleWithRunLoop);
    L(IOHIDManagerOpen); L(IOHIDValueGetElement); L(IOHIDValueGetIntegerValue);
    L(IOHIDElementGetUsagePage); L(IOHIDElementGetUsage); L(IOHIDElementGetReportID);
    #undef L
    return YES;
}

// ── 伪造手柄 ──
static GCExtendedGamepad *g7_eg;
static id g7_controller;

static void g7_fireProfile(GCControllerElement *el) {
    ((void(*)(id,SEL,id,id))objc_msgSend)(g7_eg,
        sel_getUid("_triggerValueChangedHandlerForElement:queue:"), el, dispatch_get_main_queue());
}
static void g7_setBtn(GCControllerButtonInput *b, float v) {
    if (!b) return;
    ((void(*)(id,SEL,float))objc_msgSend)(b, sel_getUid("setValue:"), v);
    g7_fireProfile(b);
}
static void g7_setStickAxis(GCControllerDirectionPad *pad, BOOL isX, float v) {
    if (!pad) return;
    float x = pad.xAxis.value, y = pad.yAxis.value;
    if (isX) x = v; else y = v;
    ((void(*)(id,SEL,float,float))objc_msgSend)(pad, sel_getUid("setValueForXAxis:yAxis:"), x, y);
    g7_fireProfile(pad);
}
static void g7_setDpadXY(GCControllerDirectionPad *pad, float x, float y) {
    if (!pad) return;
    ((void(*)(id,SEL,float,float))objc_msgSend)(pad, sel_getUid("setValueForXAxis:yAxis:"), x, y);
    g7_fireProfile(pad);
}

static const float G7_DEADZONE = 8.0f/127.0f;
static float g7_normAxis(long v){ float f=((float)v-127.0f)/127.0f; if(f>1)f=1; if(f<-1)f=-1; if(fabsf(f)<G7_DEADZONE)f=0; return f; }
static float g7_normTrig(long v){ float f=(float)v/255.0f; return f<0?0:(f>1?1:f); }

// ── HID 输入回调（真实 G7 Pro → 假手柄），映射同 g7fake 实测表 ──
static void g7_valueCallback(void *ctx, int result, void *sender, IOHIDValueRef value) {
    if (result != 0 || !g7_eg) return;
    IOHIDElementRef el = g7_IOHIDValueGetElement(value);
    uint32_t page = g7_IOHIDElementGetUsagePage(el);
    uint32_t usage = g7_IOHIDElementGetUsage(el);
    uint32_t rid = g7_IOHIDElementGetReportID(el);
    long v = (long)g7_IOHIDValueGetIntegerValue(value);

    BOOL isHome  = (page==0x0C && usage==0x223);
    BOOL isShare = (page==0x07 && usage==0x46);
    // rid 7 = 蓝牙(Android 复合设备手柄报告)；rid 0 = 2.4G 接收器(XInput 单一设备)。
    // 两种连接元素布局与映射完全相同，只是报告 ID 不同；同放行即同时支持两种连接。
    if (rid != 7 && rid != 0 && !isHome && !isShare) return;

    if (page == 0x01) {
        switch (usage) {
            case 0x30: g7_setStickAxis(g7_eg.leftThumbstick,  YES,  g7_normAxis(v)); return;
            case 0x31: g7_setStickAxis(g7_eg.leftThumbstick,  NO,  -g7_normAxis(v)); return;
            case 0x32: g7_setStickAxis(g7_eg.rightThumbstick, YES,  g7_normAxis(v)); return;
            case 0x35: g7_setStickAxis(g7_eg.rightThumbstick, NO,  -g7_normAxis(v)); return;
            case 0x39: {
                float x=0,y=0; const float d=0.7071f;
                switch(v){case 0:y=1;break;case 1:x=d;y=d;break;case 2:x=1;break;case 3:x=d;y=-d;break;
                          case 4:y=-1;break;case 5:x=-d;y=-d;break;case 6:x=-1;break;case 7:x=-d;y=d;break;default:break;}
                g7_setDpadXY(g7_eg.dpad, x, y); return;
            }
        }
        return;
    }
    if (page == 0x02) {
        if (usage==0xC5){ g7_setBtn(g7_eg.leftTrigger,  g7_normTrig(v)); return; }
        if (usage==0xC4){ g7_setBtn(g7_eg.rightTrigger, g7_normTrig(v)); return; }
        return;
    }
    if (page == 0x09) {
        float f = v ? 1 : 0;
        GCControllerButtonInput *b = nil;
        switch (usage) {
            case 1:  b=g7_eg.buttonA; break;   case 2:  b=g7_eg.buttonB; break;
            case 4:  b=g7_eg.buttonX; break;   case 5:  b=g7_eg.buttonY; break;
            case 7:  b=g7_eg.leftShoulder; break;  case 8:  b=g7_eg.rightShoulder; break;
            case 11: b=g7_eg.buttonOptions; break; case 12: b=g7_eg.buttonMenu; break;
            case 14: b=g7_eg.leftThumbstickButton; break; case 15: b=g7_eg.rightThumbstickButton; break;
            case 9: case 10: return;
            default: return;
        }
        g7_setBtn(b, f); return;
    }
    if (isHome)  { g7_setBtn((GCControllerButtonInput*)((id(*)(id,SEL))objc_msgSend)(g7_eg, sel_getUid("buttonHome")), v?1:0); return; }
}

// ── 启动：造手柄 + swizzle + 开 HID ──
static void g7_start(void) {
    Class GC = objc_getClass("GCController");
    if (!GC) { NSLog(@"[G7Pro] GCController 类不存在"); return; }

    g7_controller = ((id(*)(id,SEL))objc_msgSend)(GC, sel_getUid("controllerWithExtendedGamepad"));
    if (!g7_controller) { NSLog(@"[G7Pro] 造手柄失败"); return; }
    g7_eg = [(GCController*)g7_controller extendedGamepad];
    if (!g7_eg) { NSLog(@"[G7Pro] extendedGamepad 为 nil"); return; }
    ((void(*)(id,SEL,id))objc_msgSend)(g7_controller, sel_getUid("setVendorName:"), @"GameSir-G7 Pro");
    NSLog(@"[G7Pro] 假手柄就绪: %s / %s", class_getName([g7_controller class]), class_getName([g7_eg class]));

    // 让游戏看到它
    Class meta = object_getClass(GC);
    class_replaceMethod(meta, sel_getUid("controllers"),
        imp_implementationWithBlock(^NSArray*(id s){ return g7_controller?@[g7_controller]:@[]; }), "@@:");
    class_replaceMethod(meta, sel_getUid("current"),
        imp_implementationWithBlock(^id(id s){ return g7_controller; }), "@@:");

    // 开 HID
    if (!g7_loadIOKit()) return;
    IOHIDManagerRef mgr = g7_IOHIDManagerCreate(kCFAllocatorDefault, 0);
    const void *k = CFSTR("VendorID"); int vid = 0x3537;
    CFNumberRef nv = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &vid);
    CFDictionaryRef match = CFDictionaryCreate(kCFAllocatorDefault, &k, (const void**)&nv, 1,
                                               &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    g7_IOHIDManagerSetDeviceMatching(mgr, match);
    g7_IOHIDManagerRegisterInputValueCallback(mgr, g7_valueCallback, NULL);
    g7_IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
    int rc = g7_IOHIDManagerOpen(mgr, 0);
    NSLog(@"[G7Pro] IOHIDManagerOpen rc=0x%08X (0=成功;权限不足会非0)", rc);

    // 通知游戏“手柄已连接”（用框架真实常量，确保观察者匹配）
    [[NSNotificationCenter defaultCenter] postNotificationName:GCControllerDidConnectNotification object:g7_controller];
    NSLog(@"[G7Pro] 启动完成");
}

__attribute__((constructor))
static void g7_ctor(void) {
    // 延后到主队列，确保 GameController 等框架就绪
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5*NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ g7_start(); });
}
