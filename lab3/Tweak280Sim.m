























#import <UIKit/UIKit.h>
#import <CoreMotion/CoreMotion.h>
#import <QuartzCore/QuartzCore.h>
#import <Accelerate/Accelerate.h>
#import <objc/runtime.h>
#import <mach/mach.h>
#import <sys/resource.h>
#import <sys/utsname.h>
#import <notify.h>
#import <os/lock.h>
#import <dlfcn.h>
#import <math.h>
#import "AODCircle.h"

#pragma mark - API riêng của iOS

@interface SpringBoard : UIApplication
- (id)_accessibilityFrontMostApplication;
- (id)proximitySensorManager;
@end

@interface SBBacklightController : NSObject
+ (instancetype)sharedInstance;
- (void)addObserver:(id)observer;
- (BOOL)screenIsOn;
- (long long)backlightState;  
@end


@interface SBScreenWakeAnimationController : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isSleepAnimationInProgress;
- (id)delegate;  
@end

@interface SBScreenSleepCoordinator : NSObject
- (void)_performLock;
@end

@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isUILocked;
- (UIViewController *)coverSheetViewController;
- (id)lockScreenEnvironment;
@end


@interface _UILegibilitySettings : NSObject
- (UIColor *)primaryColor;
@end

@interface SBFLockScreenDateView : UIView
- (void)setDate:(NSDate *)date;
- (UIColor *)textColor;
- (void)setTextColor:(UIColor *)color;
- (_UILegibilitySettings *)legibilitySettings;
@end

@interface SBFLockScreenDateViewController : UIViewController
- (void)updateTimeNow;
@end

@interface CSProminentDisplayViewController : UIViewController
- (void)setDisplayDate:(NSDate *)date;
@end


@interface MRUNowPlayingViewController : UIViewController
- (void)setOnScreen:(BOOL)onScreen;
- (void)setDimmed:(BOOL)dimmed;
@end


@interface MTMaterialView : UIView
@end


@interface CSActivityItemViewController : UIViewController
- (void)setScreenOn:(BOOL)on;
@end


@interface CSComplicationContainerViewController : UIViewController
- (void)setScreenOff:(BOOL)off;
@end

@interface UIWindow (AODPrivate)
+ (NSArray<UIWindow *> *)allWindowsIncludingInternalWindows:(BOOL)internal onlyVisibleWindows:(BOOL)visible;
@end

@interface TUCallCenter : NSObject
+ (instancetype)sharedInstance;
- (NSUInteger)currentCallCount;
@end

@interface CMPocketStateManager : NSObject
+ (BOOL)isPocketStateAvailable;
@end

@interface SBPocketStateMonitor : NSObject
+ (instancetype)sharedInstance;
- (void)addObserver:(id)observer;
- (void)removeObserver:(id)observer;
- (long long)pocketState;
@end

@interface SBProximitySensorManager : NSObject
- (void)client:(id)client wantsProximityDetectionEnabled:(BOOL)enabled;
- (BOOL)isObjectInProximity;
@end


@interface SBHIDUISensorModeController : NSObject
- (void)_reevaluateLockStateForSource:(long long)source;
@end


extern int IOPMAssertionCreateWithName(CFStringRef type, uint32_t level, CFStringRef name, uint32_t *assertionID);
extern int IOPMAssertionRelease(uint32_t assertionID);


extern CFMutableDictionaryRef IOServiceMatching(const char *name) CF_RETURNS_RETAINED;
extern uint32_t IOServiceGetMatchingService(uint32_t port, CFDictionaryRef CF_RELEASES_ARGUMENT matching);
extern CFTypeRef IORegistryEntryCreateCFProperty(uint32_t entry, CFStringRef key, CFAllocatorRef allocator, uint32_t options) CF_RETURNS_RETAINED;
extern int IOObjectRelease(uint32_t object);




@interface _PMLowPowerMode : NSObject
+ (instancetype)sharedInstance;
- (void)setPowerMode:(long long)mode fromSource:(NSString *)source;
- (void)setPowerMode:(long long)mode fromSource:(NSString *)source withCompletion:(void (^)(BOOL done, NSError *error))completion;
@end

#pragma mark - Nhật ký trong RAM (tối đa 150 dòng, chỉ ghi sự kiện)

#ifndef AOD_VERSION
#define AOD_VERSION "không rõ"
#endif
#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE)
#define AOD_FLAVOR "RootHide"
#elif defined(THEOS_PACKAGE_SCHEME_ROOTLESS)
#define AOD_FLAVOR "rootless"
#else
#define AOD_FLAVOR "khác"
#endif

static NSMutableArray<NSString *> *gLog;
static os_unfair_lock gLogLock = OS_UNFAIR_LOCK_INIT;

static void AODLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
static void AODLog(NSString *format, ...) {
	va_list args;
	va_start(args, format);
	NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);

	static NSDateFormatter *clock;
	os_unfair_lock_lock(&gLogLock);
	if (!clock) {
		clock = [NSDateFormatter new];
		clock.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
		clock.dateFormat = @"HH:mm:ss.SSS";
		gLog = [NSMutableArray arrayWithCapacity:150];
	}
	if (gLog.count >= 150) [gLog removeObjectsInRange:NSMakeRange(0, 50)];
	[gLog addObject:[NSString stringWithFormat:@"%@  %@", [clock stringFromDate:[NSDate date]], line]];
	os_unfair_lock_unlock(&gLogLock);
}

static NSString *AODLogText(void) {
	os_unfair_lock_lock(&gLogLock);
	NSString *text = [gLog componentsJoinedByString:@"\n"] ?: @"";
	os_unfair_lock_unlock(&gLogLock);
	return text;
}

#pragma mark - Cài đặt

static NSString *const kDomain = @"com.aodx.tweak";

typedef NS_ENUM(NSInteger, AODStyle) {
	AODStyleApple = 0,   
	AODStyleMinimal = 1  
};

static struct {
	BOOL enabled;
	AODStyle style;
	BOOL notifications;       
	BOOL wallpaperBlur;       
	float wallpaperSoftness;  
	float wallpaperLight;     
	BOOL wallpaperCircle;     
	BOOL clockAbove;          
	BOOL wallpaperSink;       
	NSInteger timeFormat;     
	float brightness;         
	NSInteger duration;       
	BOOL lowBatteryOff;       
	BOOL pixelShift;
	float shiftRange;         
	NSInteger shiftInterval;  
	BOOL pocketMode;
	BOOL saver;               
	BOOL nightOff;            
	NSInteger nightFrom;      
	NSInteger nightTo;
} P;

static double AODPreference(NSString *key, double fallback, double min, double max) {
	id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
	double number = [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : fallback;
	return MAX(min, MIN(max, number));
}

static void AODLoadPreferences(void) {
	CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
	P.enabled       = AODPreference(@"enabled", 1, 0, 1) > 0;
	P.style         = (AODStyle)AODPreference(@"style", 0, 0, 1);
	P.notifications = AODPreference(@"notifications", 0, 0, 1) > 0;
	P.wallpaperCircle = AODPreference(@"wallpaperCircle", 0, 0, 1) > 0;
	P.clockAbove     = AODPreference(@"circleClock", 0, 0, 1) > 0;
	P.wallpaperBlur  = !P.wallpaperCircle && AODPreference(@"wallpaperBlur", 0, 0, 1) > 0;
	P.wallpaperSoftness = (float)AODPreference(@"wallpaperSoftness", 25, 0, 100);
	P.wallpaperLight = (float)AODPreference(@"wallpaperLight", 35, 10, 70);
	P.wallpaperSink  = !P.wallpaperCircle && AODPreference(@"wallpaperSink", 0, 0, 1) > 0;
	P.timeFormat    = (NSInteger)AODPreference(@"timeFormat", 0, 0, 2);
	P.brightness    = (float)AODPreference(@"brightness", 12, 1, 40);
	P.duration      = (NSInteger)AODPreference(@"duration", 0, 0, 3600);
	P.lowBatteryOff = AODPreference(@"lowBatteryOff", 1, 0, 1) > 0;
	P.pixelShift    = AODPreference(@"pixelShift", 1, 0, 1) > 0;
	P.shiftRange    = (float)AODPreference(@"shiftRange", 12, 2, 40);
	P.shiftInterval = (NSInteger)AODPreference(@"shiftInterval", 60, 15, 3600);
	P.pocketMode    = AODPreference(@"pocketMode", 1, 0, 1) > 0;
	P.saver         = AODPreference(@"saver", 0, 0, 1) > 0;
	P.nightOff      = AODPreference(@"nightOff", 0, 0, 1) > 0;
	P.nightFrom     = (NSInteger)AODPreference(@"nightFrom", 23, 0, 23);
	P.nightTo       = (NSInteger)AODPreference(@"nightTo", 6, 0, 23);
}


static void AODStorePreference(NSString *key, id value) {
	CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)kDomain);
	CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
}

#pragma mark - Điều khiển tấm nền (BackBoardServices)




typedef void (*AODSetFactor)(float factor, float duration, int flag0, int flag1);

static struct {
	void (*willUnblank)(void);
	void (*setBlanked)(bool blanked);
	AODSetFactor setFactor;
	AODSetFactor setFactorSilently;
	float (*getFactor)(void);
	float (*getBrightness)(void);
	bool (*objectNear)(void);
	BOOL (*stateIsActive)(long long backlightState);
	BOOL (*pocketStateIsObscured)(long long pocketState);
	bool (*gestalt)(CFStringRef question);
} Sys;



static BOOL gUseSilentSetter = NO;

static void AODResolveSymbols(void) {
	Sys.willUnblank       = dlsym(RTLD_DEFAULT, "BKSDisplayServicesWillUnblank");
	Sys.setBlanked        = dlsym(RTLD_DEFAULT, "BKSDisplayServicesSetScreenBlanked");
	Sys.setFactor         = dlsym(RTLD_DEFAULT, "BKSHIDServicesSetBacklightFactorWithFadeDuration");
	Sys.setFactorSilently = dlsym(RTLD_DEFAULT, "BKSHIDServicesSetBacklightFactorWithFadeDurationSilently");
	Sys.getFactor         = dlsym(RTLD_DEFAULT, "BKSHIDServicesGetBacklightFactor");
	Sys.getBrightness     = dlsym(RTLD_DEFAULT, "BKSDisplayBrightnessGetCurrent");
	Sys.objectNear        = dlsym(RTLD_DEFAULT, "BKSHIDServicesGetObjectWithinProximity");
	Sys.stateIsActive     = dlsym(RTLD_DEFAULT, "SBBacklightStateIsActive");
	Sys.pocketStateIsObscured = dlsym(RTLD_DEFAULT, "SBPocketStateIsInPocketOrObscuredScreen");
	Sys.gestalt           = dlsym(RTLD_DEFAULT, "MGGetBoolAnswer");
	gUseSilentSetter = Sys.setFactorSilently != NULL;
}

static BOOL AODPanelAvailable(void) {
	return Sys.setBlanked && Sys.setFactor;
}



static BOOL gWallpaperStays = NO;  

static float AODPanelFactor(void) {
	float level = Sys.getBrightness ? Sys.getBrightness() : (float)[UIScreen mainScreen].brightness;
	float floorFactor = powf(300.0f, -MAX(0.0f, MIN(1.0f, level)));
	float wanted = gWallpaperStays ? MAX(P.brightness, P.wallpaperLight) : P.brightness;
	return MIN(1.0f, MAX(wanted / 100.0f, floorFactor));
}

static void AODSetPanelFactor(float factor, float fade) {
	if (gUseSilentSetter) Sys.setFactorSilently(factor, fade, 1, 1);
	else Sys.setFactor(factor, fade, 0, 0);
}

static void AODPanelOn(float factor, float fade) {
	if (Sys.willUnblank) Sys.willUnblank();
	Sys.setBlanked(false);
	AODSetPanelFactor(factor, fade);
}

static BOOL AODPanelIsDim(void) {
	return Sys.getFactor && Sys.getFactor() < 0.9f;
}


static BOOL *AODBoolIvar(id object, const char *name) {
	Ivar ivar = class_getInstanceVariable(object_getClass(object), name);
	const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
	if (!type || (type[0] != 'B' && type[0] != 'c')) return NULL;
	return (BOOL *)((uint8_t *)(__bridge void *)object + ivar_getOffset(ivar));
}

static id AODObjectIvar(id object, const char *name) {
	Ivar ivar = object ? class_getInstanceVariable(object_getClass(object), name) : NULL;
	const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
	return type && type[0] == '@' ? object_getIvar(object, ivar) : nil;
}

#pragma mark - Giữ tấm nền sáng trong lúc iOS tắt máy


static volatile BOOL gKeepPanelLit = NO;
static volatile float gPanelFactor = 0.2f;
static volatile float gPanelFade = 0.4f;  




static const double kQuickSleep = 0.08;
static volatile BOOL gQuickSleep = NO;

static double AODSleepDuration(double duration) {
	return gQuickSleep ? MIN(duration, kQuickSleep) : duration;
}



static void (*gSystemSetBlanked)(bool blanked) = NULL;

static void AODBlankFromSystem(bool blanked) {
	if (blanked && gKeepPanelLit) AODLog(@"iOS ngắt tấm nền: giữ lại");
	else if (gSystemSetBlanked) gSystemSetBlanked(blanked);
}



static void AODSkipWakeDip(float factor, float level) {
	if (factor > 0.0f && factor < 0.05f && level > factor) AODSetPanelFactor(level, 0.0f);
}


static void AODReclaimPanel(float fade) {
	if (gKeepPanelLit) AODSetPanelFactor(gPanelFactor, fade);
}



static BOOL AODHoldBlank(id provider) {
	if (!gKeepPanelLit) return NO;
	BOOL *blanked = AODBoolIvar(provider, "_lock_caBlanked");
	if (!blanked) return NO;
	*blanked = YES;
	AODLog(@"iOS ngắt tấm nền: giữ lại");
	return YES;
}

#pragma mark - Trạng thái máy

static SBBacklightController *AODBacklight(void) {
	Class cls = objc_getClass("SBBacklightController");
	return [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
}

static BOOL AODScreenIsOn(void) {
	SBBacklightController *backlight = AODBacklight();
	return [backlight respondsToSelector:@selector(screenIsOn)] && [backlight screenIsOn];
}

static BOOL AODStateIsOn(long long state) {
	return Sys.stateIsActive ? Sys.stateIsActive(state) : (state == 1 || state == 2);
}



static BOOL AODNativeIsSupported(void) {
	return Sys.gestalt && (Sys.gestalt(CFSTR("DeviceSupportsAlwaysOnTime")) || Sys.gestalt(CFSTR("DeviceSupportsAlwaysOnDisplay")));
}

static BOOL AODStateIsNativeAOD(long long state) {
	return state == 3 && AODNativeIsSupported();
}

static BOOL AODDeviceIsLocked(void) {
	Class cls = objc_getClass("SBLockScreenManager");
	SBLockScreenManager *manager = [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
	return [manager respondsToSelector:@selector(isUILocked)] && [manager isUILocked];
}




static SBScreenSleepCoordinator *AODSleepCoordinator(void) {
	Class cls = objc_getClass("SBScreenWakeAnimationController");
	SBScreenWakeAnimationController *controller = [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
	if (![controller respondsToSelector:@selector(delegate)] || ![controller respondsToSelector:@selector(isSleepAnimationInProgress)]) return nil;
	SBScreenSleepCoordinator *coordinator = [controller delegate];
	BOOL *didLock = coordinator ? AODBoolIvar(coordinator, "_didLock") : NULL;
	if (!didLock || *didLock || ![coordinator respondsToSelector:@selector(_performLock)]) return nil;
	return [controller isSleepAnimationInProgress] ? coordinator : nil;
}

static BOOL AODCallIsActive(void) {
	Class cls = objc_getClass("TUCallCenter");
	TUCallCenter *center = [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
	return [center respondsToSelector:@selector(currentCallCount)] && [center currentCallCount] > 0;
}

static BOOL AODIsCharging(void) {
	UIDeviceBatteryState state = [UIDevice currentDevice].batteryState;
	return state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull;
}

static BOOL AODBatteryIsTooLow(void) {
	float level = [UIDevice currentDevice].batteryLevel;
	return P.lowBatteryOff && !AODIsCharging() && level >= 0.0f && level < 0.20f;
}


static BOOL AODIsNight(void) {
	if (!P.nightOff || P.nightFrom == P.nightTo) return NO;
	NSInteger hour = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]];
	if (P.nightFrom < P.nightTo) return hour >= P.nightFrom && hour < P.nightTo;
	return hour >= P.nightFrom || hour < P.nightTo;
}

#pragma mark - Chế độ nguồn điện thấp của iOS



static BOOL AODLowPowerIsOn(void) {
	return [NSProcessInfo processInfo].lowPowerModeEnabled;
}


static dispatch_queue_t AODSaverQueue(void) {
	static dispatch_queue_t queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ queue = dispatch_queue_create("com.aodx.tweak.saver", DISPATCH_QUEUE_SERIAL); });
	return queue;
}

static void AODSetLowPower(BOOL on) {
	dispatch_async(AODSaverQueue(), ^{
		if (on) AODStorePreference(@"saverOn", @YES);  
		Class cls = objc_getClass("_PMLowPowerMode");
		_PMLowPowerMode *control = [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
		if ([control respondsToSelector:@selector(setPowerMode:fromSource:)]) {
			[control setPowerMode:on fromSource:@"SpringBoard"];
		} else if ([control respondsToSelector:@selector(setPowerMode:fromSource:withCompletion:)]) {
			[control setPowerMode:on fromSource:@"SpringBoard" withCompletion:^(BOOL done, NSError *error) {}];
		}
	});
}

#pragma mark - Đo lượng pin đã dùng


typedef struct {
	CFAbsoluteTime time;  
	float percent;        
	double charge;        
	double cpu;           
	uint64_t wakeups;     
} AODMeter;

static AODMeter AODReadMeter(void) {
	AODMeter meter = {0};
	meter.time = CFAbsoluteTimeGetCurrent();
	meter.percent = [UIDevice currentDevice].batteryLevel;
	struct rusage usage = {0};
	getrusage(RUSAGE_SELF, &usage);
	meter.cpu = usage.ru_utime.tv_sec + usage.ru_stime.tv_sec + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
	task_power_info_data_t power = {0};
	mach_msg_type_number_t count = TASK_POWER_INFO_COUNT;
	if (task_info(mach_task_self(), TASK_POWER_INFO, (task_info_t)&power, &count) == KERN_SUCCESS) meter.wakeups = power.task_interrupt_wakeups;
	return meter;
}

static double AODBatteryCharge(void) {
	uint32_t battery = IOServiceGetMatchingService(0, IOServiceMatching("IOPMPowerSource"));
	if (!battery) return 0.0;
	id charge = CFBridgingRelease(IORegistryEntryCreateCFProperty(battery, CFSTR("AppleRawCurrentCapacity"), kCFAllocatorDefault, 0));
	IOObjectRelease(battery);
	return [charge isKindOfClass:[NSNumber class]] ? [charge doubleValue] : 0.0;
}

static NSString *AODDurationText(double seconds) {
	long minutes = (long)(seconds / 60.0);
	if (minutes < 1) return [NSString stringWithFormat:@"%.0f giây", seconds];
	if (minutes < 60) return [NSString stringWithFormat:@"%ld phút", minutes];
	NSString *hours = [NSString stringWithFormat:@"%ld giờ", minutes / 60];
	return minutes % 60 ? [hours stringByAppendingFormat:@" %ld phút", minutes % 60] : hours;
}

#pragma mark - Mặt đồng hồ

@interface AODFaceView : UIView
- (void)refresh;
- (void)shift;
- (void)resetShift;
@end

@implementation AODFaceView {
	UIStackView *_stack;
	UILabel *_time, *_date, *_battery;
	UIImageView *_batteryIcon, *_boltIcon;
	NSDateFormatter *_timeFormatter, *_dateFormatter;
	NSInteger _dx, _dy;
}

- (instancetype)initWithFrame:(CGRect)frame {
	if (!(self = [super initWithFrame:frame])) return nil;
	self.userInteractionEnabled = NO;

	NSLocale *locale = [NSLocale autoupdatingCurrentLocale];
	NSString *hourPattern = [NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:locale];
	NSCharacterSet *dayPeriod = [NSCharacterSet characterSetWithCharactersInString:@"abB"];
	BOOL phoneUses12Hour = [hourPattern rangeOfCharacterFromSet:dayPeriod].location != NSNotFound;
	BOOL use12Hour = P.timeFormat == 2 || (P.timeFormat == 0 && phoneUses12Hour);
	_timeFormatter = [NSDateFormatter new];
	_timeFormatter.locale = locale;
	_timeFormatter.dateFormat = use12Hour ? @"h:mm" : @"HH:mm";
	_dateFormatter = [NSDateFormatter new];
	_dateFormatter.locale = locale;
	[_dateFormatter setLocalizedDateFormatFromTemplate:@"EEEEdMMMM"];

	
	_date = [self labelWithFont:[UIFont systemFontOfSize:19 weight:UIFontWeightRegular] white:0.72];
	_time = [self labelWithFont:[UIFont monospacedDigitSystemFontOfSize:86 weight:UIFontWeightThin] white:0.92];
	_battery = [self labelWithFont:[UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightRegular] white:0.62];
	_batteryIcon = [self iconWithWhite:0.62];
	_boltIcon = [self iconWithWhite:0.62];
	_boltIcon.image = [self symbol:@"bolt.fill" size:12];

	UIStackView *batteryRow = [[UIStackView alloc] initWithArrangedSubviews:@[_batteryIcon, _battery, _boltIcon]];
	batteryRow.axis = UILayoutConstraintAxisHorizontal;
	batteryRow.alignment = UIStackViewAlignmentCenter;
	batteryRow.spacing = 6;

	_stack = [[UIStackView alloc] initWithArrangedSubviews:@[_date, _time, batteryRow]];
	_stack.axis = UILayoutConstraintAxisVertical;
	_stack.alignment = UIStackViewAlignmentCenter;
	_stack.spacing = 2;
	_stack.translatesAutoresizingMaskIntoConstraints = NO;
	[self addSubview:_stack];
	[NSLayoutConstraint activateConstraints:@[
		[_stack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
		[_stack.centerYAnchor constraintEqualToAnchor:self.topAnchor constant:frame.size.height * 0.34]
	]];
	return self;
}

- (UILabel *)labelWithFont:(UIFont *)font white:(CGFloat)white {
	UILabel *label = [UILabel new];
	label.font = font;
	label.textColor = [UIColor colorWithWhite:white alpha:1.0];
	label.textAlignment = NSTextAlignmentCenter;
	return label;
}

- (UIImageView *)iconWithWhite:(CGFloat)white {
	UIImageView *view = [UIImageView new];
	view.tintColor = [UIColor colorWithWhite:white alpha:1.0];
	return view;
}

- (UIImage *)symbol:(NSString *)name size:(CGFloat)size {
	UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightLight];
	return [UIImage systemImageNamed:name withConfiguration:config];
}

- (void)setText:(NSString *)text forLabel:(UILabel *)label {
	if (![label.text isEqualToString:text]) label.text = text;
}

- (void)refresh {
	NSDate *now = [NSDate date];
	[self setText:[_timeFormatter stringFromDate:now] forLabel:_time];
	[self setText:[_dateFormatter stringFromDate:now] forLabel:_date];

	float level = [UIDevice currentDevice].batteryLevel;
	NSInteger percent = level < 0.0f ? -1 : lroundf(level * 100.0f);
	NSString *text = percent < 0 ? @"" : [NSString stringWithFormat:@"%ld%%", (long)percent];
	if (![_battery.text isEqualToString:text]) {
		_battery.text = text;
		NSString *symbol = percent > 87 ? @"battery.100" : percent > 62 ? @"battery.75" : percent > 37 ? @"battery.50" : percent > 10 ? @"battery.25" : @"battery.0";
		_batteryIcon.image = [self symbol:symbol size:17];
	}
	BOOL charging = AODIsCharging();
	if (_boltIcon.hidden == charging) _boltIcon.hidden = !charging;
}


- (void)shift {
	[self layoutIfNeeded];
	CGFloat scale = [UIScreen mainScreen].scale;
	UIEdgeInsets safe = self.safeAreaInsets;
	CGSize size = _stack.bounds.size;
	CGFloat roomX = (self.bounds.size.width - size.width) / 2.0 - 8.0;
	CGFloat roomY = _stack.center.y - size.height / 2.0 - safe.top - 8.0;
	NSInteger rangeX = MAX(1, MIN((NSInteger)lroundf(P.shiftRange), (NSInteger)(roomX * scale)));
	NSInteger rangeY = MAX(1, MIN((NSInteger)lroundf(P.shiftRange), (NSInteger)(roomY * scale)));

	NSInteger dx = 0, dy = 0;
	do {
		dx = (NSInteger)arc4random_uniform((uint32_t)(2 * rangeX + 1)) - rangeX;
		dy = (NSInteger)arc4random_uniform((uint32_t)(2 * rangeY + 1)) - rangeY;
	} while (dx == _dx && dy == _dy);
	_dx = dx;
	_dy = dy;
	_stack.transform = CGAffineTransformMakeTranslation(dx / scale, dy / scale);
}

- (void)resetShift {
	_dx = _dy = 0;
	_stack.transform = CGAffineTransformIdentity;
}

@end

@interface AODViewController : UIViewController
@end

@implementation AODViewController
- (BOOL)_canShowWhileLocked { return YES; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end



@interface AODWindow : UIWindow
@end

@implementation AODWindow
+ (BOOL)_isSecure { return YES; }
- (BOOL)_shouldCreateContextAsSecure { return YES; }
- (BOOL)_canBecomeKeyWindow { return NO; }
- (BOOL)_canAffectStatusBarAppearance { return NO; }
- (BOOL)_ignoresHitTest { return YES; }
@end

#pragma mark - Màn hình khóa thật trên nền đen (kiểu Giống Apple)

static const CGFloat kBlackLevel = 99999.0;   
static const CGFloat kCoverLevel = 100000.0;  
static const CGFloat kClockZoom = 0.97;        
static CFTimeInterval gSinkTime = 0.5;         
static BOOL gWallpaperVanishes = NO;           
static const CFTimeInterval kFrontTime = 0.2;  
static const CFTimeInterval kReturnTime = 0.35; 
static const CFTimeInterval kReturnWithWallpaper = 0.45; 
static const CFTimeInterval kClockTime = 0.45; 

static NSString *const kHide = @"aodx.hide", *const kShow = @"aodx.show", *const kZoom = @"aodx.zoom", *const kMove = @"aodx.move";

static void AODReturnWallpaper(CGFloat zoom, CGPoint offset, UIImage *edge, CFTimeInterval duration);
static UIView *AODFindView(UIView *view, NSString *name, BOOL visible, NSInteger depth);

static CABasicAnimation *AODAnimation(NSString *keyPath, id from, id to, CFTimeInterval duration) {
	CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:keyPath];
	animation.fromValue = from;
	animation.toValue = to;
	animation.duration = MAX(duration, 0.001);
	animation.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
	return animation;
}



static void AODHold(CALayer *layer, NSString *key, NSString *keyPath, id from, id to, CFTimeInterval duration) {
	CABasicAnimation *animation = AODAnimation(keyPath, from, to, duration);
	animation.fillMode = kCAFillModeForwards;
	animation.removedOnCompletion = NO;
	[layer addAnimation:animation forKey:key];
}

static void AODRelease(CALayer *layer, NSString *key, NSString *keyPath, CFTimeInterval duration) {
	if (![layer animationForKey:key]) return;
	id from = [(layer.presentationLayer ?: layer) valueForKeyPath:keyPath];
	[layer removeAnimationForKey:key];
	if (duration > 0.0) [layer addAnimation:AODAnimation(keyPath, from, nil, duration) forKey:key];
}


static void AODReturnLayer(CALayer *layer, CGFloat zoom, CGFloat x, CGFloat y, CFTimeInterval duration, CAMediaTimingFunction *curve) {
	NSArray<CABasicAnimation *> *animations = @[AODAnimation(@"transform.scale", @(zoom), nil, duration), AODAnimation(@"transform.translation.x", @(x), nil, duration), AODAnimation(@"transform.translation.y", @(y), nil, duration)];
	NSArray<NSString *> *keys = @[kZoom, @"aodx.x", @"aodx.y"];
	for (NSUInteger i = 0; i < keys.count; i++) {
		if (curve) animations[i].timingFunction = curve;
		[layer addAnimation:animations[i] forKey:keys[i]];
	}
}


static struct {
	BOOL on;
	AODCircle shape;
	CGFloat widgetMove, listMove;
} gCircle;



static id AODPart(id owner, SEL getter, const char *ivar, Class expected) {
	id part = nil;
	if ([owner respondsToSelector:getter]) part = ((id (*)(id, SEL))[owner methodForSelector:getter])(owner, getter);
	if (!part) part = AODObjectIvar(owner, ivar);
	return [part isKindOfClass:expected] ? part : nil;
}


static UIViewController *AODCoverSheet(void) {
	Class cls = objc_getClass("SBLockScreenManager");
	id manager = [cls respondsToSelector:@selector(sharedInstance)] ? [cls sharedInstance] : nil;
	UIViewController *cover = AODPart(manager, @selector(coverSheetViewController), "_coverSheetViewController", [UIViewController class]);
	if (cover) return cover;
	id environment = AODPart(manager, @selector(lockScreenEnvironment), "_lockScreenEnvironment", [NSObject class]);
	return AODPart(environment, @selector(rootViewController), "_rootViewController", [UIViewController class]);
}


static UIView *AODClockView(void) {
	UIViewController *cover = AODCoverSheet();
	UIView *clock = AODPart(cover, @selector(dateView), "_dateView", [UIView class]);
	return clock ?: AODPart(cover.viewIfLoaded, @selector(dateView), "_dateView", [UIView class]);
}

static UIViewController *AODClockDisplay(void) {
	return AODPart(AODClockView(), @selector(prominentDisplayViewController), "_prominentDisplayViewController", [UIViewController class]);
}

#pragma mark - Widget của màn hình khóa




static BOOL gKeepWidgets = NO;
static BOOL gAdjustingWidgets = NO;  
static const void *kWidgetsWantedOff = &kWidgetsWantedOff;


static BOOL AODWidgetsShouldTurnOff(id container, BOOL off) {
	if (!gAdjustingWidgets) objc_setAssociatedObject(container, kWidgetsWantedOff, @(off), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	return off && !gKeepWidgets;
}


static NSArray<CSComplicationContainerViewController *> *AODWidgetContainers(void) {
	Class cls = objc_getClass("CSComplicationContainerViewController");
	NSMutableArray *containers = [NSMutableArray array];
	if (!cls || ![cls instancesRespondToSelector:@selector(setScreenOff:)]) return containers;
	const char *names[] = { "_complicationContainerViewController", "_inlineComplicationContainerViewController", "_landscapeInlineComplicationContainerViewController" };
	UIViewController *cover = AODCoverSheet();
	for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
		id container = AODObjectIvar(cover, names[i]);
		if ([container isKindOfClass:cls]) [containers addObject:container];
	}
	return containers;
}

static void AODTurnWidgets(BOOL off) {
	gAdjustingWidgets = YES;
	for (CSComplicationContainerViewController *container in AODWidgetContainers()) {
		BOOL *isOff = AODBoolIvar(container, "_screenOff");
		if (!isOff || *isOff == off) continue;
		
		if (off && ![objc_getAssociatedObject(container, kWidgetsWantedOff) boolValue]) continue;
		if (!off) objc_setAssociatedObject(container, kWidgetsWantedOff, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		[container setScreenOff:off];
		AODLog(@"widget: %@", off ? @"trả về trạng thái tắt" : @"bật lại nội dung");
	}
	gAdjustingWidgets = NO;
}

#pragma mark - Trình phát nhạc của màn hình khóa





static const void *kMusicWantedOff = &kMusicWantedOff;
static const void *kMusicWantedDim = &kMusicWantedDim;


static UIViewController *AODList(void) {
	return P.notifications ? AODPart(AODCoverSheet(), @selector(mainPageContentViewController), "_mainPageContentViewController", [UIViewController class]) : nil;
}

static UIView *AODMusicArea(void) {
	return AODList().viewIfLoaded;
}



static BOOL AODMusicShouldSleep(UIViewController *player, const void *wanted, BOOL asleep) {
	if (!gAdjustingWidgets) objc_setAssociatedObject(player, wanted, @(asleep), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	if (!asleep || !gKeepWidgets) return asleep;
	UIView *area = AODMusicArea();
	return !(area && [player.viewIfLoaded isDescendantOfView:area]);
}

static MRUNowPlayingViewController *AODMusicPlayerIn(UIView *view, Class cls, NSInteger depth) {
	UIResponder *owner = view.nextResponder;
	if ([owner isKindOfClass:cls]) return (MRUNowPlayingViewController *)owner;
	if (depth <= 0) return nil;
	for (UIView *subview in view.subviews) {
		MRUNowPlayingViewController *player = AODMusicPlayerIn(subview, cls, depth - 1);
		if (player) return player;
	}
	return nil;
}

static MRUNowPlayingViewController *AODMusicPlayer(void) {
	Class cls = objc_getClass("MRUNowPlayingViewController");
	UIView *area = cls ? AODMusicArea() : nil;
	return area ? AODMusicPlayerIn(area, cls, 24) : nil;
}




static const void *kActivityWantedOff = &kActivityWantedOff;

static NSHashTable<CSActivityItemViewController *> *AODActivities(void) {
	static NSHashTable *activities;
	if (!activities) activities = [NSHashTable weakObjectsHashTable];
	return activities;
}


static BOOL AODActivityShouldStayOn(CSActivityItemViewController *activity, BOOL on) {
	[AODActivities() addObject:activity];
	if (!gAdjustingWidgets) objc_setAssociatedObject(activity, kActivityWantedOff, @(!on), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	return on || (gKeepWidgets && P.notifications);
}

static void AODTurnActivities(BOOL off) {
	if (!off && !P.notifications) return;
	for (CSActivityItemViewController *activity in AODActivities().allObjects) {
		BOOL *isOn = AODBoolIvar(activity, "_screenOn");
		if (!isOn || *isOn == !off) continue;
		
		if (off && ![objc_getAssociatedObject(activity, kActivityWantedOff) boolValue]) continue;
		if (!off) objc_setAssociatedObject(activity, kActivityWantedOff, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		gAdjustingWidgets = YES;
		[activity setScreenOn:!off];
		gAdjustingWidgets = NO;
		AODLog(@"hoạt động trực tiếp: %@", off ? @"trả về trạng thái tắt" : @"bật lại nội dung");
	}
}

static void AODTurnMusic(BOOL off) {
	AODTurnActivities(off);
	MRUNowPlayingViewController *player = AODMusicPlayer();
	if (!player) return;
	const struct { const char *ivar; const void *wanted; SEL setter; BOOL asleep; } flags[] = {
		{ "_onScreen", kMusicWantedOff, @selector(setOnScreen:), NO },
		{ "_dimmed", kMusicWantedDim, @selector(setDimmed:), YES },
	};
	for (size_t i = 0; i < sizeof(flags) / sizeof(flags[0]); i++) {
		BOOL *value = AODBoolIvar(player, flags[i].ivar);
		if (!value || ![player respondsToSelector:flags[i].setter]) continue;
		BOOL sleeping = (*value == flags[i].asleep);
		if (sleeping == off) continue;
		
		if (off && ![objc_getAssociatedObject(player, flags[i].wanted) boolValue]) continue;
		if (!off) objc_setAssociatedObject(player, flags[i].wanted, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		gAdjustingWidgets = YES;
		BOOL newValue = off ? flags[i].asleep : !flags[i].asleep;
		if (i == 0) [player setOnScreen:newValue];
		else [player setDimmed:newValue];
		gAdjustingWidgets = NO;
		AODLog(@"trình phát nhạc: %s -> %d", flags[i].ivar, newValue);
	}
}



static __weak CADisplayLink *gMusicLink;  
static CAFrameRateRange gMusicRate;       

static UIView *AODSubviewOfClass(UIView *view, Class cls, NSInteger depth) {
	if ([view isKindOfClass:cls]) return view;
	if (depth <= 0) return nil;
	for (UIView *subview in view.subviews) {
		UIView *found = AODSubviewOfClass(subview, cls, depth - 1);
		if (found) return found;
	}
	return nil;
}

static void AODRestoreMusicRate(void) {
	gMusicLink.preferredFrameRateRange = gMusicRate;
	gMusicLink = nil;
}


static void AODSlowMusicRate(void) {
	Class cls = objc_getClass("MRUNowPlayingTimeControlsView");
	UIView *timeView = cls ? AODSubviewOfClass(AODMusicPlayer().viewIfLoaded, cls, 12) : nil;
	CADisplayLink *link = AODPart(timeView, @selector(displayLink), "_displayLink", [CADisplayLink class]);
	if (!link || link.preferredFrameRateRange.preferred == 1.0f) return;
	AODRestoreMusicRate();
	gMusicLink = link;
	gMusicRate = link.preferredFrameRateRange;
	link.preferredFrameRateRange = CAFrameRateRangeMake(1.0f, 1.0f, 1.0f);
	AODLog(@"trình phát nhạc: phần thời gian vẽ 1 lần mỗi giây");
}

#pragma mark - Nền của thẻ nhạc và thẻ thông báo





static BOOL AODHasContent(UIView *view) {
	for (UIView *subview in view.subviews) {
		if (subview.hidden) continue;
		if ([subview isKindOfClass:[UILabel class]] || [subview isKindOfClass:[UIImageView class]] || [subview isKindOfClass:[UIControl class]] || AODHasContent(subview)) return YES;
	}
	return NO;
}

static BOOL AODIsGlass(UIView *view) {
	Class backdrop = objc_getClass("CABackdropLayer");
	CALayer *glass = [view.layer isKindOfClass:backdrop] ? view.layer : nil;
	if (!glass) {
		for (CALayer *layer in view.layer.sublayers) {
			if ([layer isKindOfClass:backdrop] && ![layer.delegate isKindOfClass:[UIView class]]) { glass = layer; break; }
		}
	}
	
	return glass && ![[glass valueForKey:@"captureOnly"] boolValue] && !AODHasContent(view);
}

static void AODFindGlass(UIView *view, NSMutableArray<UIView *> *found) {
	if (view.hidden || view.alpha < 0.01) return;
	
	Class vibrancy = objc_getClass("BSUIVibrancyEffectView");
	if (vibrancy && [view isKindOfClass:vibrancy]) return;
	if (AODIsGlass(view)) {
		[found addObject:view];
		return;
	}
	for (UIView *subview in view.subviews) AODFindGlass(subview, found);
}

static CGFloat AODCardRadius(UIView *glass) {
	UIView *view = glass;
	for (int i = 0; view && i < 4; i++, view = view.superview) {
		if (view.layer.cornerRadius > 0.5 && fabs(view.bounds.size.height - glass.bounds.size.height) < 2.0) return view.layer.cornerRadius;
	}
	return MIN(20.0, glass.bounds.size.height / 2.0);
}

@interface AODStage : NSObject
@property (nonatomic, readonly) BOOL raised;
@property (nonatomic, readonly) CGPoint offset;  
@property (nonatomic, readonly) CGFloat coverLevel;  
@property (nonatomic) BOOL wallpaperStays;  
@property (nonatomic, strong) UIImage *wallpaperEdge;  
- (void)keepWidgets;
- (void)restWidgets;
- (BOOL)raiseFromLockScreen:(BOOL)fromLockScreen;
- (void)hold;
- (void)updateClock;
- (void)shift;
- (void)stepBackWithin:(CFTimeInterval)duration;
- (void)lowerForWake;
- (void)lowerSilently;
- (void)recordLayout;
- (NSString *)layoutDescription;
- (void)darkenCardsWithFade:(CFTimeInterval)fade;
- (NSArray<UIView *> *)viewsToKeep;
@end

static __weak AODStage *gRaisedStage;  


static void AODCardsChanged(void) {
	static BOOL pending = NO;
	if (pending || !gRaisedStage) return;
	pending = YES;
	dispatch_async(dispatch_get_main_queue(), ^{
		pending = NO;
		[gRaisedStage darkenCardsWithFade:0.0];
	});
}

@implementation AODStage {
	NSMapTable<UIView *, CALayer *> *_cards;    
	__weak UIViewController *_darkList;         
	UIUserInterfaceStyle _listStyle;            
	__weak UIWindow *_coverWindow;
	__weak SBFLockScreenDateView *_whiteClock;  
	UIColor *_clockColor;                       
	CGFloat _originalLevel;
	NSHashTable<CALayer *> *_hiddenLayers, *_shownLayers;
	NSHashTable<CALayer *> *_lateLayers;  
	NSHashTable<UIView *> *_movedViews;   
	BOOL _steppedBack;
	NSHashTable<UIView *> *_unhiddenViews;
	__weak UIVisualEffectView *_wakeEffect;  
	BOOL _lowering;
	CADisplayLink *_wakeLink;
	CFTimeInterval _wakeStart;
	NSUInteger _generation;
	NSInteger _dx, _dy;
	NSString *_lastLayout;
}

- (CGFloat)coverLevel {
	return _originalLevel;
}

- (instancetype)init {
	if (!(self = [super init])) return nil;
	_hiddenLayers = [NSHashTable weakObjectsHashTable];
	_shownLayers = [NSHashTable weakObjectsHashTable];
	_unhiddenViews = [NSHashTable weakObjectsHashTable];
	_cards = [NSMapTable weakToStrongObjectsMapTable];
	_lateLayers = [NSHashTable weakObjectsHashTable];
	_movedViews = [NSHashTable weakObjectsHashTable];
	return self;
}

#pragma mark Widget

- (void)keepWidgets {
	gKeepWidgets = YES;
	AODTurnWidgets(NO);
	AODTurnMusic(NO);
}


- (void)restWidgets {
	AODRestoreMusicRate();
	if (!gKeepWidgets) return;
	gKeepWidgets = NO;
	AODTurnWidgets(YES);
	AODTurnMusic(YES);
}

#pragma mark Đưa lên


- (void)stepBackWithin:(CFTimeInterval)duration {
	CALayer *layer = _coverWindow.layer;
	if (_raised && ![layer animationForKey:kZoom]) AODHold(layer, kZoom, @"transform.scale", @1, @(kClockZoom), duration);
	if (!_raised) return;
	
	
	CGSize screen = _coverWindow.bounds.size;
	for (CALayer *hidden in _hiddenLayers.allObjects) {
		if (CGSizeEqualToSize(hidden.bounds.size, screen) && ![hidden animationForKey:kZoom]) AODHold(hidden, kZoom, @"transform.scale", @1, @(1.0 / kClockZoom), duration);
	}
	_steppedBack = YES;
	[self makeRoomWithin:duration > 0.0 ? kCircleClose : 0.0];
}


- (void)makeRoomWithin:(CFTimeInterval)duration {
	if (!gCircle.on) return;
	UIView *clock = AODClockView(), *list = AODList().viewIfLoaded;
	
	
	CALayer *shadow = AODFindView(clock, @"BSUIVibrancyShadowView", NO, 6).layer;
	if (shadow && ![shadow animationForKey:kHide]) {
		AODHold(shadow, kHide, @"opacity", @((shadow.presentationLayer ?: shadow).opacity), @0, duration * 0.3);
		[_hiddenLayers addObject:shadow];
	}
	for (UIView *view in self.viewsToKeep) {
		CGFloat move = view == clock ? gCircle.shape.clockMove : view == list ? gCircle.listMove : gCircle.widgetMove;
		if (fabs(move) < 0.5 || [view.layer animationForKey:kMove]) continue;
		BOOL carried = NO;  
		for (UIView *moved in _movedViews) carried = carried || (moved != view && [view isDescendantOfView:moved]);
		if (carried) continue;
		CABasicAnimation *animation = AODAnimation(@"transform.translation.y", @0, @(move), duration);
		animation.timingFunction = AODClockMoveCurve();
		animation.fillMode = kCAFillModeForwards;
		animation.removedOnCompletion = NO;
		[view.layer addAnimation:animation forKey:kMove];
		[_movedViews addObject:view];
	}
}


- (BOOL)raiseFromLockScreen:(BOOL)fromLockScreen {
	[self finishLowering];
	if (_raised) return YES;
	UIWindow *window = AODCoverSheet().viewIfLoaded.window;
	if (!window || window.hidden || !self.viewsToKeep.count) return NO;

	_raised = YES;
	gRaisedStage = self;
	_coverWindow = window;
	_originalLevel = window.windowLevel;
	[self keepWidgets];
	_dx = _dy = 0;
	_offset = CGPointZero;
	[self updateClock];
	[self holdWithFade:fromLockScreen ? 0.25 : 0.0];

	
	AODHold(window.layer, kShow, @"opacity", @1, @1, 0.0);
	window.windowLevel = kCoverLevel;
	return YES;
}




- (UIView *)wholeEffectAround:(UIView *)view {
	Class vibrancy = objc_getClass("BSUIVibrancyEffectView");
	UIView *stop = AODCoverSheet().viewIfLoaded, *whole = view;
	for (UIView *parent = view.superview; parent && parent != stop; parent = parent.superview) {
		if ((vibrancy && [parent isKindOfClass:vibrancy]) || [parent isKindOfClass:[UIVisualEffectView class]]) whole = parent;
	}
	return whole;
}


- (NSArray<UIView *> *)viewsToKeep {
	UIViewController *cover = AODCoverSheet();
	UIWindow *window = cover.viewIfLoaded.window;
	NSMutableArray<UIView *> *views = [NSMutableArray array];
	void (^keep)(UIView *) = ^(UIView *view) {
		if (view && window && view.window == window && ![views containsObject:view]) [views addObject:view];
	};
	keep(AODClockView());
	if (!views.count) return views;
	UIViewController *widgets = AODPart(cover, @selector(complicationContainerViewController), "_complicationContainerViewController", [UIViewController class]);
	keep([self wholeEffectAround:widgets.viewIfLoaded]);
	if (P.notifications) {
		UIViewController *list = AODPart(cover, @selector(mainPageContentViewController), "_mainPageContentViewController", [UIViewController class]);
		keep(list.viewIfLoaded);
	}
	return views;
}

#pragma mark Giữ nguyên



- (void)hold {
	UIWindow *window = _coverWindow;
	if (!_raised || !window) return;
	if (gKeepWidgets) {
		AODTurnWidgets(NO);
		AODTurnMusic(NO);
		AODSlowMusicRate();
	}
	if (window.windowLevel != kCoverLevel) {
		AODLog(@"iOS đổi mức cửa sổ màn hình khóa thành %.0f, đưa lên lại", window.windowLevel);
		_originalLevel = window.windowLevel;
		window.windowLevel = kCoverLevel;
	}
	[self holdWithFade:0.0];
	[self keepVisible:window.layer];
}

- (void)holdWithFade:(CFTimeInterval)fade {
	UIWindow *window = _coverWindow;
	NSArray<UIView *> *kept = self.viewsToKeep;
	if (!window || !kept.count) return;

	NSMutableArray<CALayer *> *unwanted = [NSMutableArray array];
	[self collectBranchesIn:window without:kept into:unwanted];
	for (CALayer *layer in unwanted) {
		if ([layer animationForKey:kHide]) continue;
		CGFloat opacity = (layer.presentationLayer ?: layer).opacity;
		AODHold(layer, kHide, @"opacity", @(opacity), @0, fade);
		[_hiddenLayers addObject:layer];
	}
	for (UIView *view in kept) {
		for (UIView *parent = view; parent; parent = parent.superview) {
			if (parent.hidden) {
				parent.hidden = NO;
				[_unhiddenViews addObject:parent];
			}
			if (parent != window) [self keepVisible:parent.layer];
		}
	}

	
	
	UIView *display = AODClockDisplay().viewIfLoaded ?: AODClockView();
	UIView *timeView = AODPart(display, @selector(timeView), "_timeView", [UIView class]) ?: AODObjectIvar(display, "_timeLabel");
	if (timeView) [self keepVisible:timeView.layer];
	
	UIView *dateLine = AODPart(display, @selector(subtitleView), "_subtitleView", [UIView class]) ?: AODObjectIvar(display, "_dateSubtitleView");
	BOOL replaced = AODObjectIvar(display, "_customSubtitleView") || AODObjectIvar(display, "_transientSubtitleView");
	if (dateLine && !replaced) [self keepVisible:dateLine.layer];
	[self whitenClock];
	[self darkenCardsWithFade:fade];
	if (_steppedBack) [self makeRoomWithin:0.0];  
}

- (void)darkenCardsWithFade:(CFTimeInterval)fade {
	UIView *list = P.wallpaperBlur ? nil : AODMusicArea();  
	if (!_raised || !list) return;
	NSMutableArray<UIView *> *glasses = [NSMutableArray array];
	AODFindGlass(list, glasses);
	for (UIView *old in _cards.keyEnumerator.allObjects) {
		if ([glasses containsObject:old]) continue;
		[[_cards objectForKey:old] removeFromSuperlayer];
		[_cards removeObjectForKey:old];
		[old.layer removeAnimationForKey:kHide];
		[_hiddenLayers removeObject:old.layer];
	}
	NSMutableArray<NSString *> *names = [NSMutableArray array];
	for (UIView *glass in glasses) {
		if (![glass.layer animationForKey:kHide]) {
			AODHold(glass.layer, kHide, @"opacity", @((glass.layer.presentationLayer ?: glass.layer).opacity), @0, fade);
			[_hiddenLayers addObject:glass.layer];
			[names addObject:[NSString stringWithFormat:@"%@ %.0fx%.0f", [glass class], glass.bounds.size.width, glass.bounds.size.height]];
		}
		[self placeCardUnder:glass fade:fade];
	}
	if (names.count) AODLog(@"thẻ nhạc và thông báo: tắt %lu lớp kính: %@", (unsigned long)names.count, [names componentsJoinedByString:@", "]);
	if (glasses.count) [self useDarkStyleIn:AODList()];
}



- (void)useDarkStyleIn:(UIViewController *)list {
	if (!list || _darkList == list || list.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) return;
	[self restoreListStyle];
	_darkList = list;
	_listStyle = list.overrideUserInterfaceStyle;
	list.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
}

- (void)restoreListStyle {
	_darkList.overrideUserInterfaceStyle = _listStyle;
	_darkList = nil;
}

- (void)placeCardUnder:(UIView *)glass fade:(CFTimeInterval)fade {
	CGSize size = glass.bounds.size;
	UIView *parent = glass.superview;
	if (!parent || size.width < 40.0 || size.height < 30.0 || size.height > _coverWindow.bounds.size.height * 0.8) return;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	CALayer *card = [_cards objectForKey:glass];
	if (!card) {
		card = [CALayer layer];
		card.backgroundColor = [UIColor colorWithWhite:0.075 alpha:1.0].CGColor;  
		card.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
		card.borderWidth = 1.0 / [UIScreen mainScreen].scale;
		card.cornerCurve = kCACornerCurveContinuous;
		if (fade > 0.0) [card addAnimation:AODAnimation(@"opacity", @0, @1, fade) forKey:kShow];
		[_cards setObject:card forKey:glass];
	}
	if (card.superlayer != parent.layer) [parent.layer insertSublayer:card below:glass.layer];
	if (!CGRectEqualToRect(card.frame, glass.frame)) card.frame = glass.frame;
	card.cornerRadius = AODCardRadius(glass);
	card.zPosition = glass.layer.zPosition;
	[CATransaction commit];
}


- (void)removeCardsWithFade:(CFTimeInterval)fade {
	gRaisedStage = nil;
	[self restoreListStyle];
	NSArray<CALayer *> *cards = _cards.objectEnumerator.allObjects;
	[_cards removeAllObjects];
	if (fade <= 0.0) {
		for (CALayer *card in cards) [card removeFromSuperlayer];
		return;
	}
	for (CALayer *card in cards) AODHold(card, kHide, @"opacity", @1, @0, fade);
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(fade * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		for (CALayer *card in cards) [card removeFromSuperlayer];
	});
}



- (void)whitenClock {
	SBFLockScreenDateView *clock = (SBFLockScreenDateView *)AODClockView();
	if (_whiteClock || AODClockDisplay() || ![clock respondsToSelector:@selector(textColor)] || ![clock respondsToSelector:@selector(setTextColor:)] || ![clock respondsToSelector:@selector(legibilitySettings)]) return;
	UIColor *color = [clock textColor] ?: [[clock legibilitySettings] primaryColor];
	CGFloat red = 1.0, green = 1.0, blue = 1.0;
	if (![color getRed:&red green:&green blue:&blue alpha:NULL] || 0.3 * red + 0.59 * green + 0.11 * blue > 0.5) return;
	_whiteClock = clock;
	_clockColor = [clock textColor];
	[clock setTextColor:[UIColor whiteColor]];
}

- (void)restoreClockColor {
	[_whiteClock setTextColor:_clockColor];
	_whiteClock = nil;
	_clockColor = nil;
}



- (void)collectBranchesIn:(UIView *)parent without:(NSArray<UIView *> *)kept into:(NSMutableArray<CALayer *> *)unwanted {
	for (UIView *view in parent.subviews) {
		if ([kept containsObject:view]) continue;
		BOOL containsKept = NO;
		for (UIView *wanted in kept) {
			if ([wanted isDescendantOfView:view]) { containsKept = YES; break; }
		}
		if (containsKept) [self collectBranchesIn:view without:kept into:unwanted];
		else [unwanted addObject:view.layer];
	}
}


- (void)keepVisible:(CALayer *)layer {
	if ([layer animationForKey:kHide]) {
		[layer removeAnimationForKey:kHide];
		if (layer != _coverWindow.layer) [layer removeAnimationForKey:kZoom];
		[_hiddenLayers removeObject:layer];
	}
	if ([layer.animationKeys.lastObject isEqualToString:kShow]) return;
	AODHold(layer, kShow, @"opacity", @1, @1, 0.0);
	[_shownLayers addObject:layer];
}


- (void)updateClock {
	NSDate *now = [NSDate date];
	id controller = AODPart(AODCoverSheet(), @selector(dateViewController), "_dateViewController", [UIViewController class]);
	if ([controller respondsToSelector:@selector(updateTimeNow)]) [controller updateTimeNow];
	id clock = AODClockView();
	if ([clock respondsToSelector:@selector(setDate:)]) [clock setDate:now];
	id display = AODClockDisplay();
	if ([display respondsToSelector:@selector(setDisplayDate:)]) [display setDisplayDate:now];
}


- (void)shift {
	if (!_raised) return;
	NSInteger range = MAX(1, (NSInteger)lroundf(P.shiftRange));
	NSInteger dx = 0, dy = 0;
	do {
		dx = (NSInteger)arc4random_uniform((uint32_t)(2 * range + 1)) - range;
		dy = (NSInteger)arc4random_uniform((uint32_t)(2 * range + 1)) - range;
	} while (dx == _dx && dy == _dy);
	_dx = dx;
	_dy = dy;
	CGFloat scale = [UIScreen mainScreen].scale;
	_offset = CGPointMake(dx / scale, dy / scale);
	_coverWindow.layer.sublayerTransform = CATransform3DMakeTranslation(_offset.x, _offset.y, 0.0);
}

#pragma mark Trả lại


- (void)lowerForWake {
	AODRestoreMusicRate();
	gKeepWidgets = NO;  
	if (!_raised) return;
	_raised = _steppedBack = NO;
	_lowering = YES;
	[self removeCardsWithFade:0.25];
	[self restoreClockColor];
	[self updateClock];

	[self returnFromDistance];
	
	UIView *floating = gCircle.on ? AODFindView(_coverWindow, @"PBUIPosterFloatingLayerReplica", NO, 8) : nil;
	for (CALayer *layer in _hiddenLayers.allObjects) {
		[layer removeAnimationForKey:kZoom];
		UIView *owner = [layer.delegate isKindOfClass:[UIView class]] ? (UIView *)layer.delegate : nil;
		if (floating && owner && [floating isDescendantOfView:owner]) {
			[_lateLayers addObject:layer];
			continue;
		}
		UIVisualEffectView *effect = (UIVisualEffectView *)layer.delegate;
		if (_wallpaperStays && [effect isKindOfClass:[UIVisualEffectView class]] && CGSizeEqualToSize(effect.bounds.size, _coverWindow.bounds.size)) {
			_wakeEffect = effect;  
			continue;
		}
		AODRelease(layer, kHide, @"opacity", _wallpaperStays ? 0.4 : 0.25);
	}
	[_hiddenLayers removeAllObjects];

	_wakeStart = CACurrentMediaTime();
	_wakeLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(wakeTick)];
	[_wakeLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
	NSUInteger generation = _generation;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if (self->_generation == generation) [self finishLowering];
	});
}




- (void)returnFromDistance {
	UIWindow *window = _coverWindow;
	CALayer *root = window.layer;
	CGFloat zoom = [root animationForKey:kZoom] ? [[(root.presentationLayer ?: root) valueForKeyPath:@"transform.scale"] doubleValue] : 1.0;
	CGFloat dx = root.sublayerTransform.m41, dy = root.sublayerTransform.m42;
	CFTimeInterval duration = gCircle.on ? kCircleOpen : _wallpaperEdge ? kReturnWithWallpaper : kReturnTime;
	CAMediaTimingFunction *curve = gCircle.on ? AODCircleOpenCurve() : nil;
	[root removeAnimationForKey:kZoom];
	root.sublayerTransform = CATransform3DIdentity;

	NSMutableSet<UIView *> *parts = [NSMutableSet set];
	for (UIView *view in self.viewsToKeep) [parts addObject:[self movablePartAround:view]];
	NSMapTable<UIView *, NSNumber *> *moves = [NSMapTable strongToStrongObjectsMapTable];
	for (UIView *view in _movedViews.allObjects) {
		CGFloat move = [view.layer animationForKey:kMove] ? [[(view.layer.presentationLayer ?: view.layer) valueForKeyPath:@"transform.translation.y"] doubleValue] : 0.0;
		[view.layer removeAnimationForKey:kMove];
		if ([parts containsObject:view]) {
			[moves setObject:@(move) forKey:view];  
		} else if (move != 0.0) {
			CABasicAnimation *animation = AODAnimation(@"transform.translation.y", @(move), nil, duration);
			animation.timingFunction = AODCircleOpenCurve();
			[view.layer addAnimation:animation forKey:kMove];
		}
	}
	[_movedViews removeAllObjects];
	CGPoint middle = CGPointMake(CGRectGetMidX(window.bounds), CGRectGetMidY(window.bounds));
	for (UIView *part in parts) {
		CGPoint center = [part.superview convertPoint:part.center toView:window];
		CGFloat x = (zoom - 1.0) * (center.x - middle.x) + zoom * dx, y = (zoom - 1.0) * (center.y - middle.y) + zoom * (dy + [moves objectForKey:part].doubleValue);
		AODReturnLayer(part.layer, zoom, x, y, duration, curve);
	}
	if (_wallpaperEdge) AODReturnWallpaper(zoom, CGPointMake(zoom * dx, zoom * dy), _wallpaperEdge, duration);
}


- (UIView *)movablePartAround:(UIView *)view {
	UIWindow *window = _coverWindow;
	for (UIView *parent = view.superview; parent && parent != window; parent = parent.superview) {
		for (UIView *sibling in parent.subviews) {
			if (CGSizeEqualToSize(sibling.bounds.size, window.bounds.size) && [_hiddenLayers containsObject:sibling.layer]) return view;
		}
		view = parent;
	}
	return view;
}



- (void)wakeTick {
	CFTimeInterval elapsed = CACurrentMediaTime() - _wakeStart;
	if (elapsed >= 0.6) return [self finishLowering];
	if (elapsed >= 0.3) [self restoreLevel];
	for (CALayer *layer in _shownLayers.allObjects) [self keepVisible:layer];
}

- (void)finishLowering {
	if (!_lowering) return;
	_lowering = NO;
	_generation++;
	AODRelease(_wakeEffect.layer, kHide, @"opacity", _wakeEffect.effect ? 0.2 : 0.0);
	_wakeEffect = nil;
	for (CALayer *layer in _lateLayers.allObjects) AODRelease(layer, kHide, @"opacity", 0.1);
	[_lateLayers removeAllObjects];
	[self restoreLevel];
	[self releaseShownLayers];
	[_unhiddenViews removeAllObjects];
}


- (void)lowerSilently {
	[self finishLowering];
	[self restWidgets];
	if (!_raised) return;
	_raised = _steppedBack = NO;
	for (UIView *view in _movedViews.allObjects) [view.layer removeAnimationForKey:kMove];
	[_movedViews removeAllObjects];
	[self removeCardsWithFade:0.0];
	[self restoreClockColor];
	for (CALayer *layer in _hiddenLayers.allObjects) {
		[layer removeAnimationForKey:kHide];
		[layer removeAnimationForKey:kZoom];
	}
	[_hiddenLayers removeAllObjects];
	[self releaseShownLayers];
	for (UIView *view in _unhiddenViews.allObjects) view.hidden = YES;
	[_unhiddenViews removeAllObjects];
	[_coverWindow.layer removeAnimationForKey:kZoom];
	_coverWindow.layer.sublayerTransform = CATransform3DIdentity;
	[self restoreLevel];
}

- (void)releaseShownLayers {
	[_wakeLink invalidate];
	_wakeLink = nil;
	for (CALayer *layer in _shownLayers.allObjects) [layer removeAnimationForKey:kShow];
	[_shownLayers removeAllObjects];
	[_coverWindow.layer removeAnimationForKey:kShow];
}

- (void)restoreLevel {
	UIWindow *window = _coverWindow;
	if (window.windowLevel == kCoverLevel) window.windowLevel = _originalLevel;
}

#pragma mark Chẩn đoán


- (void)recordLayout {
	NSMutableArray<NSString *> *lines = [NSMutableArray array];
	if ([UIWindow respondsToSelector:@selector(allWindowsIncludingInternalWindows:onlyVisibleWindows:)]) {
		for (UIWindow *window in [UIWindow allWindowsIncludingInternalWindows:YES onlyVisibleWindows:YES]) {
			[lines addObject:[NSString stringWithFormat:@"cửa sổ %@ mức %.0f mờ %.2f", [window class], window.windowLevel, window.alpha]];
		}
	}
	MRUNowPlayingViewController *player = AODMusicPlayer();
	BOOL *onScreen = player ? AODBoolIvar(player, "_onScreen") : NULL, *dimmed = player ? AODBoolIvar(player, "_dimmed") : NULL;
	[lines addObject:[NSString stringWithFormat:@"trình phát nhạc %@ onScreen=%d dimmed=%d", player ? @"có" : @"không có", onScreen ? *onScreen : -1, dimmed ? *dimmed : -1]];
	for (CSActivityItemViewController *activity in AODActivities().allObjects) {
		BOOL *isOn = AODBoolIvar(activity, "_screenOn");
		[lines addObject:[NSString stringWithFormat:@"hoạt động trực tiếp screenOn=%d trong cây=%d", isOn ? *isOn : -1, activity.viewIfLoaded.window != nil]];
	}
	NSMutableArray<UIView *> *glasses = [NSMutableArray array];
	if (AODMusicArea()) AODFindGlass(AODMusicArea(), glasses);
	for (UIView *glass in glasses) {
		[lines addObject:[NSString stringWithFormat:@"kính %@ trong %@ %.0fx%.0f%@", [glass class], [glass.superview class], glass.bounds.size.width, glass.bounds.size.height,
			[_cards objectForKey:glass] ? @" [đã thay nền tối]" : [glass.layer animationForKey:kHide] ? @" [đã tắt]" : @" [đang hiện]"]];
	}
	if (_coverWindow) [self describe:_coverWindow depth:0 into:lines];
	_lastLayout = [lines componentsJoinedByString:@"\n"];
}

- (void)describe:(UIView *)view depth:(NSInteger)depth into:(NSMutableArray<NSString *> *)lines {
	if (depth > 14 || lines.count >= 170) return;
	BOOL hiddenByTweak = [view.layer animationForKey:kHide] != nil;
	BOOL shownByTweak = [view.layer animationForKey:kShow] != nil;
	CGRect frame = view.frame;
	NSString *indent = [@"" stringByPaddingToLength:(NSUInteger)depth withString:@" " startingAtIndex:0];
	[lines addObject:[NSString stringWithFormat:@"%@%@ %.2f%@%@ (%.0f,%.0f %.0fx%.0f)", indent, [view class], view.alpha,
		view.hidden ? @" hidden" : @"", hiddenByTweak ? @" [ẩn]" : shownByTweak ? @" [giữ]" : @"",
		frame.origin.x, frame.origin.y, frame.size.width, frame.size.height]];
	if (hiddenByTweak) return;
	for (UIView *subview in view.subviews) [self describe:subview depth:depth + 1 into:lines];
}

- (NSString *)layoutDescription {
	if (_raised) [self recordLayout];
	return _lastLayout ?: @"(chưa có)";
}

@end

#pragma mark - Hình nền trong AOD


static UIWindow *AODWallpaperWindow(void) {
	if (![UIWindow respondsToSelector:@selector(allWindowsIncludingInternalWindows:onlyVisibleWindows:)]) return nil;
	UIWindow *found = nil;
	for (UIWindow *window in [UIWindow allWindowsIncludingInternalWindows:YES onlyVisibleWindows:YES]) {
		if (window.screen != [UIScreen mainScreen] || ![NSStringFromClass([window class]) containsString:@"Wallpaper"]) continue;
		if (!found || window.windowLevel > found.windowLevel) found = window;
	}
	return found;
}

static CGContextRef AODCreateBitmap(size_t width, size_t height) {
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(space);
	if (context) CGContextSetInterpolationQuality(context, kCGInterpolationMedium);
	return context;
}


static BOOL AODImageIsBlack(UIImage *image) {
	CGContextRef context = AODCreateBitmap(24, 48);
	if (!context) return YES;
	CGContextDrawImage(context, CGRectMake(0.0, 0.0, 24.0, 48.0), image.CGImage);
	const uint8_t *pixels = CGBitmapContextGetData(context);
	size_t stride = CGBitmapContextGetBytesPerRow(context);
	BOOL black = YES;
	for (size_t y = 0; y < 48 && black; y++) {
		for (size_t x = 0; x < 24 && black; x++) {
			const uint8_t *pixel = pixels + y * stride + x * 4;
			black = pixel[0] < 10 && pixel[1] < 10 && pixel[2] < 10;
		}
	}
	CGContextRelease(context);
	return black;
}



static BOOL AODBlurBitmap(CGContextRef context, double radius) {
	size_t height = CGBitmapContextGetHeight(context), stride = CGBitmapContextGetBytesPerRow(context);
	vImage_Buffer source = { CGBitmapContextGetData(context), height, CGBitmapContextGetWidth(context), stride }, target = source;
	target.data = malloc(stride * height);
	if (!target.data) return NO;
	void *spare = target.data;
	uint32_t box = (uint32_t)floor(sqrt(4.0 * radius * radius + 1.0));
	if (box % 2 == 0) box--;
	long smaller = lround((12.0 * radius * radius - 3.0 * box * box - 12.0 * box - 9.0) / (-4.0 * box - 4.0));
	for (long pass = 0; pass < 3; pass++) {
		uint32_t kernel = pass < smaller ? box : box + 2;
		if (kernel < 3) continue;
		vImageBoxConvolve_ARGB8888(&source, &target, NULL, 0, 0, kernel, kernel, NULL, kvImageEdgeExtend);
		vImage_Buffer swap = source;
		source = target;
		target = swap;
	}
	if (source.data == spare) memcpy(target.data, source.data, stride * height);
	free(spare);
	return YES;
}

static const CGFloat kPaperMargin = 30.0;  




static UIImage *AODPaperImage(UIImage *image, CGFloat blur, CGFloat scale) {
	size_t margin = (size_t)lround(kPaperMargin * scale), width = (size_t)lround(image.size.width * scale), height = (size_t)lround(image.size.height * scale);
	size_t columns = width + 2 * margin, rows = height + 2 * margin;
	CGContextRef context = width > 0 && height > 0 ? AODCreateBitmap(columns, rows) : NULL;
	if (!context) return nil;
	CGContextDrawImage(context, CGRectMake(margin, margin, width, height), image.CGImage);
	uint8_t *pixels = CGBitmapContextGetData(context);
	size_t stride = CGBitmapContextGetBytesPerRow(context);
	for (size_t y = margin; y < margin + height; y++) {
		uint32_t *line = (uint32_t *)(pixels + y * stride);
		for (size_t x = 0; x < margin; x++) {
			line[x] = line[margin];
			line[columns - 1 - x] = line[margin + width - 1];
		}
	}
	for (size_t y = 0; y < margin; y++) {
		memcpy(pixels + y * stride, pixels + margin * stride, stride);
		memcpy(pixels + (rows - 1 - y) * stride, pixels + (margin + height - 1) * stride, stride);
	}
	UIImage *result = nil;
	if (blur <= 0.0 || AODBlurBitmap(context, blur * scale)) {
		CGImageRef picture = CGBitmapContextCreateImage(context);
		if (picture) result = [UIImage imageWithCGImage:picture];
		CGImageRelease(picture);
	}
	CGContextRelease(context);
	return result;
}


static UIView *AODFindView(UIView *view, NSString *name, BOOL visible, NSInteger depth) {
	if (visible && (view.hidden || view.alpha < 0.01)) return nil;
	UIResponder *owner = view.nextResponder;
	if ([NSStringFromClass([view class]) isEqualToString:name]) return view;
	if ([owner isKindOfClass:[UIViewController class]] && [NSStringFromClass([owner class]) isEqualToString:name]) return view;
	if (depth <= 0) return nil;
	for (UIView *subview in view.subviews) {
		UIView *found = AODFindView(subview, name, visible, depth - 1);
		if (found) return found;
	}
	return nil;
}



static UIView *AODFloatingWallpaper(UIWindow *wallpaper) {
	UIWindow *cover = AODCoverSheet().viewIfLoaded.window;
	if (!cover || cover == wallpaper || !AODFindView(cover, @"PBUIPosterFloatingLayerReplica", YES, 8)) return nil;
	return AODFindView(wallpaper, @"PBUIPosterFloatingView", NO, 14);
}

static UIImage *AODDrawWallpaper(UIView *view, UIView *floating, CGFloat scale) {
	UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
	format.opaque = YES;
	format.scale = scale;
	format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
	UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size format:format];
	UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
		[view drawViewHierarchyInRect:view.bounds afterScreenUpdates:NO];
		[floating drawViewHierarchyInRect:[floating convertRect:floating.bounds toView:view] afterScreenUpdates:NO];
	}];
	return AODImageIsBlack(image) ? nil : image;
}

static BOOL AODAppIsOpen(void) {
	SpringBoard *board = (SpringBoard *)[UIApplication sharedApplication];
	return [board respondsToSelector:@selector(_accessibilityFrontMostApplication)] && [board _accessibilityFrontMostApplication];
}



static UIImage *AODLockWallpaperPicture(UIWindow *wallpaper, CGFloat scale) {
	UIView *lock = AODFindView(wallpaper, @"PBUIPosterLockViewController", NO, 8);
	UIView *holder = lock ? AODFindView(lock, @"PBUISnapshotReplicaView", NO, 4) : nil;
	UIImage *picture = nil;
	for (UIImageView *view in holder.subviews) {
		if ([view isKindOfClass:[UIImageView class]] && view.image) picture = view.image;
	}
	CGSize size = wallpaper.bounds.size;
	if (!picture || fabs(picture.size.width / picture.size.height - size.width / size.height) > 0.01) return nil;
	UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
	format.opaque = YES;
	format.scale = scale;
	format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
	UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
		[picture drawInRect:(CGRect){ CGPointZero, size }];
	}];
	return AODImageIsBlack(image) ? nil : image;
}


static UIImage *AODWallpaperImage(BOOL locked, CGFloat scale) {
	UIWindow *window = AODWallpaperWindow();
	if (!window) {
		AODLog(@"hình nền: không thấy cửa sổ hình nền");
		return nil;
	}
	CFTimeInterval start = CACurrentMediaTime();
	NSString *source = @"ảnh iOS giữ sẵn";
	UIImage *image = locked && !AODDeviceIsLocked() ? AODLockWallpaperPicture(window, scale) : nil;
	if (!image) {
		UIView *floating = AODFloatingWallpaper(window);
		image = AODDrawWallpaper(window, floating, scale);
		source = floating ? @"cửa sổ hình nền + phần nổi" : @"cửa sổ hình nền";
	}
	if (gWallpaperVanishes && (P.wallpaperBlur || P.wallpaperCircle)) {
		
		static UIImage *last = nil;
		if (image) {
			last = image;
		} else if (AODAppIsOpen()) {
			image = last;
			source = @"lần trước";
		}
	}
	AODLog(@"hình nền: %@ từ %@, cỡ %.2f, %.0f ms", image ? @"lấy" : @"ảnh đen", source, scale, (CACurrentMediaTime() - start) * 1000.0);
	return image;
}



@interface AODPaperView : UIView
+ (instancetype)paperWithFrame:(CGRect)frame;
@property (nonatomic, readonly) BOOL circle;  
@property (nonatomic, readonly) BOOL stays;  
@property (nonatomic, readonly) UIImage *edge;  
- (void)sinkWithin:(CFTimeInterval)duration;
- (void)riseWithin:(CFTimeInterval)duration;
- (void)moveBy:(CGPoint)offset;
@end


static CGFloat AODPaperBlur(void) {
	return 1.2 + 11.8 * pow(P.wallpaperSoftness / 100.0, 1.5);
}



static CGFloat AODPaperShade(void) {
	CGFloat light = 0.55 * MIN(1.0, P.wallpaperLight / MAX(P.wallpaperLight, P.brightness));
	return 1.0 - pow(light, 1.0 / 2.2);
}

@implementation AODPaperView {
	UIImageView *_picture;
	UIImageView *_soft;  
	UIView *_disc;       
	CAGradientLayer *_mask;
	UIView *_shade;
	BOOL _closed;        
	CGPoint _offset;     
	BOOL _rising;
}

+ (instancetype)paperWithFrame:(CGRect)frame {
	if (P.wallpaperCircle) return [self circlePaperWithFrame:frame];
	if (!P.wallpaperBlur && !P.wallpaperSink) return nil;
	CFTimeInterval start = CACurrentMediaTime();
	
	
	CGFloat blur = P.wallpaperBlur ? AODPaperBlur() : 0.0;
	CGFloat scale = blur >= 6.0 ? 0.5 : blur >= 2.0 ? 1.0 : MIN(2.0, [UIScreen mainScreen].scale);
	UIImage *image = AODWallpaperImage(P.wallpaperBlur, MAX(1.0, scale)), *picture = image ? AODPaperImage(image, blur, scale) : nil;
	if (!picture) return nil;
	AODPaperView *paper = [[self alloc] initWithFrame:frame picture:picture];
	if (!paper->_stays && P.wallpaperSink) {
		
		UIImage *lock = AODDeviceIsLocked() ? image : AODWallpaperImage(YES, 1.0) ?: image;
		paper->_edge = AODPaperImage(lock, 0.0, 1.0);
	}
	AODLog(@"hình nền: mờ %.1f điểm, xong sau %.0f ms", blur, (CACurrentMediaTime() - start) * 1000.0);
	return paper;
}



+ (instancetype)circlePaperWithFrame:(CGRect)frame {
	CFTimeInterval start = CACurrentMediaTime();
	UIImage *image = AODWallpaperImage(YES, MIN(2.0, [UIScreen mainScreen].scale));
	if (!image) return nil;
	AODPaperView *paper = [[self alloc] initWithFrame:frame picture:image];
	[paper makeCircle];
	CGFloat blur = AODPaperBlur();
	__weak AODPaperView *weakPaper = paper;
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
		UIImage *soft = AODPaperImage(image, blur, 1.0);
		dispatch_async(dispatch_get_main_queue(), ^{ [weakPaper useSoftPicture:soft]; });
	});
	AODLog(@"hình nền: thu vào hình tròn, mờ %.1f điểm, chuẩn bị %.0f ms", blur, (CACurrentMediaTime() - start) * 1000.0);
	return paper;
}

- (void)makeCircle {
	_circle = _stays = YES;
	_edge = nil;
	_picture.frame = self.bounds;  
	_disc = [[UIView alloc] initWithFrame:self.bounds];
	_soft = [[UIImageView alloc] initWithFrame:CGRectInset(self.bounds, -kPaperMargin, -kPaperMargin)];
	_soft.alpha = 0.0;
	[_disc addSubview:_picture];
	[_disc addSubview:_soft];
	[self insertSubview:_disc atIndex:0];
	_mask = AODNewCircleMask(self.bounds);
	_disc.layer.mask = _mask;
	CGPoint middle = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
	AODSetCircleMask(_mask, middle, AODCircleCovering(middle, self.bounds.size), 0.1, 0.0, nil);
}

- (void)useSoftPicture:(UIImage *)soft {
	_soft.image = soft;
	if (_closed && !_rising) [self softenWithin:0.3];
}

- (void)softenWithin:(CFTimeInterval)duration {
	if (!_soft.image || _soft.alpha > 0.0) return;
	[UIView animateWithDuration:duration delay:0.0 options:UIViewAnimationOptionCurveEaseInOut animations:^{ self->_soft.alpha = 1.0; } completion:nil];
}

- (void)closeCircleWithin:(CFTimeInterval)duration {
	_closed = YES;
	CGPoint target = CGPointMake(CGRectGetMidX(self.bounds) + _offset.x, CGRectGetMidY(self.bounds) + _offset.y);
	[UIView animateWithDuration:duration * 0.6 delay:duration * 0.4 options:UIViewAnimationOptionCurveEaseInOut animations:^{ self->_disc.center = target; } completion:nil];
	AODRunCircle(_mask, @[_picture, _soft], gCircle.shape, self.bounds.size, YES, 0.014, duration);
	[self softenWithin:duration * 0.6];
}

- (void)openCircleWithin:(CFTimeInterval)duration {
	CGPoint middle = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
	AODCircle circle = gCircle.on ? gCircle.shape : (AODCircle){ middle, 79.0, 0.0 };  
	AODRunCircle(_mask, @[_picture, _soft], circle, self.bounds.size, NO, 0.1, duration);
	
	[UIView animateWithDuration:duration * 0.2 delay:0.0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_disc.center = middle; } completion:nil];
	[UIView animateWithDuration:duration * 0.5 delay:0.0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_soft.alpha = 0.0; } completion:nil];
}

- (instancetype)initWithFrame:(CGRect)frame picture:(UIImage *)picture {
	if (!(self = [super initWithFrame:frame])) return nil;
	_stays = P.wallpaperBlur;
	self.userInteractionEnabled = NO;
	self.clipsToBounds = YES;
	_picture = [[UIImageView alloc] initWithImage:picture];
	_picture.frame = CGRectInset(self.bounds, -kPaperMargin, -kPaperMargin);
	[self addSubview:_picture];
	if (_stays) _edge = picture;
	_shade = [[UIView alloc] initWithFrame:self.bounds];
	_shade.backgroundColor = [UIColor blackColor];
	_shade.alpha = 0.0;
	[self addSubview:_shade];
	return self;
}

- (void)sinkWithin:(CFTimeInterval)duration {
	if (_circle) return [self closeCircleWithin:duration > 0.0 ? kCircleClose : 0.0];
	[UIView animateWithDuration:duration delay:0.0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
		if (P.wallpaperSink) self->_picture.transform = CGAffineTransformMakeScale(kClockZoom, kClockZoom);
		self->_shade.alpha = self->_stays ? AODPaperShade() : 1.0;
	} completion:^(BOOL finished) {
		if (!self->_stays && !self->_rising) self->_picture.image = nil;  
	}];
}

- (void)riseWithin:(CFTimeInterval)duration {
	_rising = YES;
	if (_circle) return [self openCircleWithin:duration];
	[UIView animateWithDuration:duration delay:0.0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
		self->_picture.transform = CGAffineTransformIdentity;
		self->_picture.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
		if (self->_stays) self->_shade.alpha = 0.0;
	} completion:nil];
}

- (void)moveBy:(CGPoint)offset {
	_offset = offset;
	if (_circle && !_closed) return;
	if (_stays) (_disc ?: _picture).center = CGPointMake(CGRectGetMidX(self.bounds) + offset.x, CGRectGetMidY(self.bounds) + offset.y);
}

@end



static void AODReturnWallpaper(CGFloat zoom, CGPoint offset, UIImage *edge, CFTimeInterval duration) {
	UIWindow *window = AODWallpaperWindow();
	if (!window || zoom > 0.999) return;
	static __weak UIView *previous = nil;
	[previous removeFromSuperview];
	UIImageView *border = [[UIImageView alloc] initWithImage:edge];
	border.frame = CGRectInset(window.bounds, -kPaperMargin, -kPaperMargin);
	border.userInteractionEnabled = NO;
	[window insertSubview:border atIndex:0];
	previous = border;

	CGPoint middle = CGPointMake(CGRectGetMidX(window.bounds), CGRectGetMidY(window.bounds));
	for (UIView *view in window.subviews) {
		CGFloat x = (zoom - 1.0) * (view.center.x - middle.x) + offset.x, y = (zoom - 1.0) * (view.center.y - middle.y) + offset.y;
		AODReturnLayer(view.layer, zoom, x, y, duration, nil);
	}
	
	UIView *floating = AODFindView(AODCoverSheet().viewIfLoaded.window, @"PBUIPosterFloatingLayerReplica", NO, 8);
	AODReturnLayer(floating.layer, zoom, offset.x, offset.y, duration, nil);
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((duration + 0.1) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		[border removeFromSuperview];
	});
}

#pragma mark - Chỗ của hình tròn


static CGRect AODContentRect(UIView *view, UIWindow *window) {
	CGRect whole = CGRectNull;
	for (UIView *subview in view.subviews) {
		if (!subview.hidden) whole = CGRectUnion(whole, AODContentRect(subview, window));
	}
	if (!CGRectIsNull(whole) || view.bounds.size.width < 2.0 || view.bounds.size.height < 2.0) return whole;
	BOOL drawn = view.layer.contents || view.layer.sublayers.count || [view isKindOfClass:[UILabel class]];
	return drawn ? [view convertRect:view.bounds toView:window] : CGRectNull;
}


static void AODPlanCircleNow(void) {
	UIView *clock = AODClockView();
	UIWindow *window = clock.window;
	CGSize screen = [UIScreen mainScreen].bounds.size;
	CGFloat top = MAX(20.0, window.safeAreaInsets.top);
	CGRect cluster = window ? AODContentRect(clock, window) : CGRectNull, parts = CGRectNull;
	UIView *display = AODClockDisplay().viewIfLoaded ?: clock;
	for (UIView *part in @[AODPart(display, @selector(timeView), "_timeView", [UIView class]) ?: AODObjectIvar(display, "_timeLabel") ?: [NSNull null],
		AODPart(display, @selector(subtitleView), "_subtitleView", [UIView class]) ?: AODObjectIvar(display, "_dateSubtitleView") ?: [NSNull null]]) {
		if ([part isKindOfClass:[UIView class]] && window && part.window == window) parts = CGRectUnion(parts, [part convertRect:part.bounds toView:window]);
	}
	if (cluster.size.height < 40.0 || cluster.size.height > screen.height * 0.5) cluster = parts;  
	if (!CGRectIsNull(cluster)) cluster = CGRectIntersection(cluster, (CGRect){ CGPointZero, screen });
	BOOL measured = cluster.size.height > 40.0 && cluster.size.height < screen.height * 0.5;
	if (!measured) AODLog(@"hình tròn: không đo được đồng hồ, khung %@, các phần %@", NSStringFromCGRect(clock ? [clock convertRect:clock.bounds toView:window] : CGRectNull), NSStringFromCGRect(parts));
	if (!measured) cluster = CGRectMake(0.0, top + 44.0, screen.width, 130.0);

	
	UIViewController *widgets = AODPart(AODCoverSheet(), @selector(complicationContainerViewController), "_complicationContainerViewController", [UIViewController class]);
	UIView *row = widgets.viewIfLoaded;
	CGRect rowRect = row && window && row.window == window ? AODContentRect(row, window) : CGRectNull;
	BOOL together = rowRect.size.height > 10.0 && CGRectGetMinY(rowRect) < CGRectGetMaxY(cluster) + 60.0 && CGRectGetMaxY(rowRect) > CGRectGetMinY(cluster) - 60.0;
	if (together) cluster = CGRectUnion(cluster, rowRect);

	gCircle.on = YES;
	gCircle.shape = AODPlanCircle(screen, top, cluster, P.clockAbove);
	gCircle.widgetMove = together ? gCircle.shape.clockMove : 0.0;
	gCircle.listMove = 0.0;
	if (!AODClockDisplay()) {
		
		CGFloat bottom = MAX(CGRectGetMaxY(cluster) + gCircle.shape.clockMove, gCircle.shape.center.y + gCircle.shape.radius + 8.0);
		gCircle.listMove = MAX(0.0, bottom - CGRectGetMaxY(cluster));
	}
	AODLog(@"hình tròn: tâm %.0f,%.0f bán kính %.0f; cụm đồng hồ %.0f...%.0f%@%@, dịch %+.0f", gCircle.shape.center.x, gCircle.shape.center.y, gCircle.shape.radius,
		CGRectGetMinY(cluster), CGRectGetMaxY(cluster), measured ? @"" : @" (ước chừng)", together ? @" gồm widget" : @"", gCircle.shape.clockMove);
}

#pragma mark - Bộ điều phối

typedef NS_ENUM(NSInteger, AODState) {
	AODStateIdle = 0,  
	AODStatePending,   
	AODStateShowing,   
	AODStateCovered,   
	AODStateClosing    
};

static BOOL gProximityGuardInstalled = NO;
static NSString *AODInstallBacklightHooks(BOOL *seamless);
static BOOL AODInstallWidgetHook(void);
static int AODInstallMusicHook(void);

@interface AODManager : NSObject
@property (nonatomic, readonly) AODState state;
@property (nonatomic, readonly) BOOL ownsProximity;
+ (instancetype)shared;
- (void)start;
- (void)prepareForSleep;
- (void)checkWake;
- (void)displayModeChanged;
- (void)proximityChanged;
- (void)preferencesChanged;
- (void)sendReport;
- (void)copyLog;
@end


static void AODDisplayModeChanged(long long mode, double duration) {
	if (!gKeepPanelLit) return;
	AODLog(@"iOS đổi chế độ tấm nền -> %lld trong %.2fs: giữ mức AOD", mode, duration);
	AODReclaimPanel(gPanelFade);
	dispatch_async(dispatch_get_main_queue(), ^{
		[[AODManager shared] displayModeChanged];
	});
}

@implementation AODManager {
	AODWindow *_window;        
	AODPaperView *_paper;      
	__weak AODWindow *_leaving;  
	AODFaceView *_face;        
	AODStage *_stage;          
	NSTimer *_clockTimer, *_stopTimer, *_napTimer;
	NSTimer *_coverTimer;      
	NSTimer *_faceDownTimer;   
	NSUInteger _session;       
	NSUInteger _attempts;
	NSUInteger _relights;      
	CFAbsoluteTime _relitAt;   
	CFAbsoluteTime _pendingSince;     
	CFAbsoluteTime _turningOffSince;  
	BOOL _touchedPanel;        
	BOOL _restUntilWake;       
	BOOL _seamless;            
	BOOL _sinkPending;         
	BOOL _nativeAOD;           
	uint32_t _powerAssertion;
	BOOL _holdingPower;
	CFAbsoluteTime _lastShift;
	CFAbsoluteTime _lockedAt;  
	int _blankToken, _lockToken;

	AODMeter _began;           
	BOOL _charged;             
	CFAbsoluteTime _steadySince;  
	BOOL _saverOn;             
	BOOL _saverSeen;           
	BOOL _saverTried;          

	CMMotionManager *_motion;
	SBPocketStateMonitor *_pocketMonitor;
	SBProximitySensorManager *_proximity;
}

+ (instancetype)shared {
	static AODManager *instance;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ instance = [AODManager new]; });
	return instance;
}

- (BOOL)ownsProximity {
	return _proximity != nil;
}

- (void)onMain:(dispatch_block_t)work {
	if ([NSThread isMainThread]) work();
	else dispatch_async(dispatch_get_main_queue(), work);
}


- (void)after:(NSTimeInterval)delay run:(dispatch_block_t)work {
	NSUInteger session = _session;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if (self->_session == session) work();
	});
}


- (BOOL)systemIsOn {
	if (_turningOffSince > 0 && CFAbsoluteTimeGetCurrent() - _turningOffSince < 3.0) return NO;
	return AODScreenIsOn();
}

#pragma mark Khởi động

- (void)start {
	AODResolveSymbols();
	AODLoadPreferences();
	[UIDevice currentDevice].batteryMonitoringEnabled = YES;
	_stage = [AODStage new];
	NSString *hooks = AODInstallBacklightHooks(&_seamless);
	BOOL widgets = AODInstallWidgetHook();
	int music = AODInstallMusicHook();

	SBBacklightController *backlight = AODBacklight();
	BOOL observing = [backlight respondsToSelector:@selector(addObserver:)];
	if (observing) [backlight addObserver:self];

	
	__weak AODManager *weakSelf = self;
	notify_register_dispatch("com.apple.springboard.hasBlankedScreen", &_blankToken, dispatch_get_main_queue(), ^(int token) {
		uint64_t blanked = 0;
		notify_get_state(token, &blanked);
		if (blanked) [weakSelf screenTurnedOff];
		else [weakSelf checkWake];
	});

	notify_register_dispatch("com.apple.springboard.lockstate", &_lockToken, dispatch_get_main_queue(), ^(int token) {
		[weakSelf lockStateChanged:token];
	});
	[self lockStateChanged:_lockToken];

	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	[center addObserver:self selector:@selector(batteryChanged) name:UIDeviceBatteryLevelDidChangeNotification object:nil];
	[center addObserver:self selector:@selector(batteryChanged) name:UIDeviceBatteryStateDidChangeNotification object:nil];
	BOOL lowPower = AODLowPowerIsOn();  
	[center addObserver:self selector:@selector(lowPowerChanged) name:NSProcessInfoPowerStateDidChangeNotification object:nil];
	if (AODPreference(@"saverOn", 0, 0, 1) > 0) {
		
		_saverOn = _saverSeen = YES;
		if (lowPower) [self endSaver];
		else [self forgetSaver];
	}

	AODLog(@"khởi động: backlight=%d quan sát=%d tấm nền=%d hook=%@ widget=%d nhạc=%d/3", backlight != nil, observing, AODPanelAvailable(), hooks, widgets, music);
}

#pragma mark iOS báo màn hình bật/tắt


- (BOOL)systemReportsStates {
	return [AODBacklight() respondsToSelector:@selector(backlightState)];
}

- (void)backlightController:(id)controller willAnimateBacklightToFactor:(float)factor source:(long long)source {
	if ([self systemReportsStates]) return;
	[self onMain:^{
		if (factor > 0.0f) [self screenTurnedOn];
		else [self screenWillTurnOff];
	}];
}

- (void)backlightController:(id)controller didAnimateBacklightToFactor:(float)factor source:(long long)source {
	if ([self systemReportsStates]) return;
	[self onMain:^{
		AODLog(@"iOS: màn hình -> hệ số %.2f (nguồn %lld)", factor, source);
		self->_turningOffSince = 0;
		if (factor > 0.0f) [self screenTurnedOn];
		else [self screenTurnedOff];
	}];
}

- (void)backlightController:(id)controller willTransitionToBacklightState:(long long)state source:(long long)source {
	[self onMain:^{
		if (AODStateIsOn(state)) [self screenTurnedOn];
		else if (AODStateIsNativeAOD(state)) [self nativeAODStarted];
		else [self screenWillTurnOff];
	}];
}

- (void)backlightController:(id)controller didTransitionToBacklightState:(long long)state source:(long long)source {
	[self onMain:^{
		AODLog(@"iOS: màn hình -> %lld (nguồn %lld)", state, source);
		self->_turningOffSince = 0;
		if (AODStateIsOn(state)) [self screenTurnedOn];
		else if (AODStateIsNativeAOD(state)) [self nativeAODStarted];
		else [self screenTurnedOff];
	}];
}



- (void)nativeAODStarted {
	if (!_nativeAOD) AODLog(@"AOD gốc của Apple đang chạy: nhường");
	_nativeAOD = YES;
	if (_state != AODStateIdle) [self removeOverlay];
}


- (void)checkWake {
	if (_state == AODStateIdle && !_touchedPanel && !_restUntilWake) return;
	[self after:0.1 run:^{
		if (AODScreenIsOn()) [self screenTurnedOn];
	}];
}



- (void)displayModeChanged {
	[self reclaimPanelForAWhile];
	[self after:0.1 run:^{
		if ([self systemIsOn]) [self screenTurnedOn];
	}];
	for (NSNumber *delay in @[@0.5, @1.2]) {
		[self after:delay.doubleValue run:^{
			if (self->_state == AODStateShowing) [self->_stage hold];
		}];
	}
}

- (NSString *)reasonToStayOff {
	if (!P.enabled) return @"đã tắt trong Cài đặt";
	if (_nativeAOD) return @"AOD gốc của Apple đang lo phần này";
	if (!AODPanelAvailable()) return @"không điều khiển được tấm nền";
	if (AODCallIsActive()) return @"đang có cuộc gọi";
	if (AODBatteryIsTooLow()) return @"pin dưới 20%";
	if (AODIsNight()) return @"đang trong giờ nghỉ đêm";
	return nil;
}

- (void)lockStateChanged:(int)token {
	uint64_t locked = 0;
	notify_get_state(token, &locked);
	if (!locked) {
		_lockedAt = 0;
		if (_leaving.windowLevel < kBlackLevel) _leaving.hidden = YES;  
	} else if (_lockedAt == 0) {
		_lockedAt = CFAbsoluteTimeGetCurrent();
	}
}



- (BOOL)wasOnLockScreen {
	return AODDeviceIsLocked() && _lockedAt > 0 && CFAbsoluteTimeGetCurrent() - _lockedAt > 0.4;
}


- (void)screenWillTurnOff {
	if (_state != AODStateIdle) return;
	if (AODScreenIsOn()) _restUntilWake = NO;  
	else if (_restUntilWake) return;
	_session++;  
	if ([self reasonToStayOff]) return;
	if (Sys.objectNear && Sys.objectNear()) return;  
	BOOL fromLockScreen = [self wasOnLockScreen];
	_turningOffSince = CFAbsoluteTimeGetCurrent();
	[self enterPending];
	if (P.style == AODStyleApple) [_stage keepWidgets];  

	if (P.style == AODStyleApple && _seamless && !fromLockScreen) {
		
		
		
		_sinkPending = YES;
		gQuickSleep = !AODSleepCoordinator();  
		gPanelFactor = MAX(AODPanelFactor(), Sys.getFactor ? Sys.getFactor() : 1.0f);  
		gPanelFade = 0.03f;
		[self keepPanelLit];
		
		AODPaperView *paper = [AODPaperView paperWithFrame:[UIScreen mainScreen].bounds];
		[self showBlackWindowWithFade:kFrontTime];
		[self layPaper:paper];
		[self after:0.03 run:^{
			[CATransaction flush];  
			[AODSleepCoordinator() _performLock];
			[self tryToShow];
		}];
		[self after:0.9 run:^{ [self sink]; }];
	} else {
		
		gPanelFade = 0.4f;
		[self keepPanelLit];
		AODPaperView *paper = P.style == AODStyleApple && fromLockScreen ? [AODPaperView paperWithFrame:[UIScreen mainScreen].bounds] : nil;
		
		[self showBlackWindowWithFade:paper ? gSinkTime * 0.4 : gSinkTime];
		[self layPaper:paper];
		if (paper.circle) AODPlanCircleNow();
		[paper sinkWithin:gSinkTime];
		if (P.style == AODStyleApple && fromLockScreen && [_stage raiseFromLockScreen:YES]) [_stage stepBackWithin:gSinkTime];
		
		for (NSNumber *delay in @[@0.02, @0.06, @0.12, @0.2]) [self after:delay.doubleValue run:^{ [self->_stage hold]; }];
	}
	[self reclaimPanelForAWhile];
	if (!_sinkPending) [self after:0.35 run:^{ [self tryToShow]; }];
}


- (void)prepareForSleep {
	gQuickSleep = _state == AODStateIdle && P.style == AODStyleApple && _seamless && ![self reasonToStayOff] && ![self wasOnLockScreen];
}


- (void)sink {
	if (!_sinkPending) return;
	_sinkPending = NO;
	if (_state != AODStatePending && _state != AODStateShowing) return;
	[self keepPanelLit];
	gPanelFade = kClockTime;
	AODReclaimPanel(gPanelFade);
	if (_paper.circle) AODPlanCircleNow();
	[_stage stepBackWithin:kClockTime];
	AODWindow *window = _window;
	[UIView animateWithDuration:kFrontTime delay:0.0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ window.alpha = 1.0; } completion:nil];
	if (_paper) [_paper sinkWithin:kClockTime];
	else [self raisePaperLate];
}



- (void)raisePaperLate {
	if (_paper || !_stage.raised || (!P.wallpaperBlur && !P.wallpaperCircle) || gWallpaperVanishes) return;
	AODPaperView *paper = [AODPaperView paperWithFrame:[UIScreen mainScreen].bounds];
	if (!paper) return;
	[self layPaper:paper];
	AODReclaimPanel(kClockTime);
	if (paper.circle) {
		AODPlanCircleNow();
		[_stage stepBackWithin:kClockTime];
	}
	[paper sinkWithin:0.0];
	paper.alpha = 0.0;
	[UIView animateWithDuration:kClockTime delay:0.0 options:UIViewAnimationOptionCurveEaseInOut animations:^{ paper.alpha = 1.0; } completion:nil];
}

- (void)layPaper:(AODPaperView *)paper {
	[_paper removeFromSuperview];
	_paper = paper;
	UIView *root = _window.rootViewController.view;
	if (paper) [root insertSubview:paper atIndex:0];
	_window.layer.allowsGroupOpacity = paper != nil;  
	[paper moveBy:_stage.offset];
	gWallpaperStays = paper.stays;
	if (gKeepPanelLit && !_sinkPending) gPanelFactor = AODPanelFactor();
}

#pragma mark iOS đã tắt hoặc bật xong

- (void)screenTurnedOff {
	gQuickSleep = NO;
	if (_state == AODStateShowing) {
		
		[self keepProximityAwake];
		[self lightPanelWithFade:kClockTime];
		[self after:1.2 run:^{ [self verifyPanel]; }];
	} else if (_state == AODStatePending && gKeepPanelLit) {
		
		[self lightPanelWithFade:0.2f];
	} else if (_state == AODStateIdle && !_restUntilWake) {
		NSString *reason = [self reasonToStayOff];
		if (reason) {
			AODLog(@"không hiện AOD: %@", reason);
			
			
			_restUntilWake = YES;
			if (Sys.setBlanked && !_nativeAOD && !AODScreenIsOn()) Sys.setBlanked(true);  
			return;
		}
		[self enterPending];
		[self after:0.35 run:^{ [self tryToShow]; }];
	}
}

- (void)enterPending {
	_state = AODStatePending;
	_session++;
	_pendingSince = CFAbsoluteTimeGetCurrent();
	_attempts = 0;
	_relights = 0;
	[self holdPower];
}

- (void)screenTurnedOn {
	gQuickSleep = NO;
	_turningOffSince = 0;
	_nativeAOD = NO;
	_restUntilWake = NO;
	if (_state != AODStateIdle) [self removeOverlay];
	if (!_touchedPanel) return;
	_touchedPanel = NO;

	
	
	[self after:0.35 run:^{
		if (!AODScreenIsOn() || !AODPanelIsDim() || fabsf(Sys.getFactor() - gPanelFactor) > 0.02f) return;
		AODLog(@"nâng sáng thay iOS");
		AODPanelOn(1.0f, 0.2f);
	}];

	
	
	[self after:1.0 run:^{
		if (!AODScreenIsOn()) {
			
			if (self->_state == AODStateIdle) [self screenTurnedOff];
			return;
		}
		if (!AODPanelIsDim()) return Sys.setBlanked(false);
		[self after:0.6 run:^{
			if (!AODScreenIsOn() || !AODPanelIsDim()) return;
			AODLog(@"cứu hộ: tấm nền mới sáng %.2f, đưa về 1.0", Sys.getFactor());
			AODPanelOn(1.0f, 0.2f);
		}];
	}];
}

#pragma mark Hiện / ẩn AOD

- (void)tryToShow {
	if (_state != AODStatePending) return;
	BOOL screenIsOn = AODScreenIsOn();
	if (screenIsOn && !gKeepPanelLit) return [self cancelPending:@"màn hình đã bật lại"];

	
	BOOL ready = !screenIsOn && AODDeviceIsLocked();
	if (ready && P.style == AODStyleApple && !_stage.raised && _attempts < 70) ready = [_stage raiseFromLockScreen:NO];
	if (!ready) {
		if (++_attempts < 120) return [self after:0.02 run:^{ [self tryToShow]; }];
		if (screenIsOn) {
			AODLog(@"iOS không tắt màn hình nữa");
			return [self screenTurnedOn];
		}
		return [self cancelPending:@"máy chưa khóa"];
	}
	NSString *reason = [self reasonToStayOff];
	if (reason) return [self cancelPending:reason];
	[self show];
}

- (void)cancelPending:(NSString *)reason {
	if (gKeepPanelLit) return [self stop:reason];
	AODLog(@"không hiện AOD: %@", reason);
	_state = AODStateIdle;
	_session++;
	_sinkPending = NO;
	gWallpaperStays = NO;
	[_stage lowerSilently];
	gCircle.on = NO;
	[self releasePower];
}

- (void)show {
	BOOL panelIsLit = gKeepPanelLit;
	_state = AODStateShowing;
	_session++;
	_relights = 0;
	if (!_window) [self showBlackWindowWithFade:0.0];
	if (!_stage.raised) {
		[self showFaceAnimated:panelIsLit];
		[_stage restWidgets];  
	}
	[self refreshContent];
	_lastShift = CFAbsoluteTimeGetCurrent();
	if (P.pixelShift) [self shiftContent];
	[CATransaction flush];

	if (_sinkPending) {
		AODLog(@"khóa từ ngoài màn hình khóa: đồng hồ hiện sau %.2fs", CFAbsoluteTimeGetCurrent() - _pendingSince);
		[self sink];
	} else {
		[self raisePaperLate];
		[_stage stepBackWithin:gSinkTime];
		[self keepPanelLit];
		if (panelIsLit) AODReclaimPanel(0.3f);
	}
	if (!panelIsLit) [self after:0.12 run:^{ [self lightPanelWithFade:0.6f]; }];  
	for (NSNumber *delay in @[@0.12, @0.5]) [self after:delay.doubleValue run:^{ [self->_stage hold]; }];
	[self after:1.2 run:^{
		[self sink];
		[self->_stage hold];
		[self->_stage recordLayout];
		[self verifyPanel];
		[self checkCover];  
	}];

	[self scheduleClock];
	[self startSensors];
	if (P.duration > 0) {
		_stopTimer = [NSTimer scheduledTimerWithTimeInterval:P.duration target:self selector:@selector(durationElapsed) userInfo:nil repeats:NO];
	}
	_steadySince = CFAbsoluteTimeGetCurrent();
	_saverTried = NO;
	_charged = AODIsCharging();
	_began = AODReadMeter();
	_began.charge = AODBatteryCharge();
	AODLog(@"hiện AOD: %@, %@, hệ số sáng %.3f, thời lượng %lds", _stage.raised ? @"màn hình khóa thật" : @"đồng hồ tối giản",
		panelIsLit ? @"liền mạch" : @"bật lại sau khi tắt", gPanelFactor, (long)P.duration);
}

- (AODWindow *)windowWithColor:(UIColor *)color level:(CGFloat)level {
	UIScreen *screen = [UIScreen mainScreen];
	UIWindowScene *scene = nil;
	Class systemScene = objc_getClass("SBWindowScene");
	for (UIScene *candidate in [UIApplication sharedApplication].connectedScenes) {
		if (![candidate isKindOfClass:[UIWindowScene class]] || ((UIWindowScene *)candidate).screen != screen) continue;
		scene = (UIWindowScene *)candidate;
		if (systemScene && [candidate isKindOfClass:systemScene]) break;
	}
	AODWindow *window = scene ? [[AODWindow alloc] initWithWindowScene:scene] : [[AODWindow alloc] initWithFrame:screen.bounds];
	window.frame = screen.bounds;
	window.windowLevel = level;
	window.backgroundColor = color;
	window.userInteractionEnabled = NO;
	AODViewController *controller = [AODViewController new];
	controller.view.backgroundColor = color;
	window.rootViewController = controller;
	return window;
}

- (void)showBlackWindowWithFade:(NSTimeInterval)fade {
	AODWindow *window = [self windowWithColor:[UIColor blackColor] level:kBlackLevel];
	_window = window;
	window.alpha = fade > 0.0 ? 0.0 : 1.0;
	window.hidden = NO;
	if (fade <= 0.0) return;
	UIViewAnimationOptions curve = _sinkPending ? UIViewAnimationOptionCurveEaseOut : UIViewAnimationOptionCurveEaseInOut;
	[UIView animateWithDuration:fade delay:0.0 options:curve animations:^{ window.alpha = 1.0; } completion:nil];
}

- (void)showFaceAnimated:(BOOL)animated {
	if (P.style == AODStyleApple) AODLog(@"chưa lấy được màn hình khóa thật, dùng đồng hồ tối giản");
	[self layPaper:nil];
	UIView *root = _window.rootViewController.view;
	AODFaceView *face = [[AODFaceView alloc] initWithFrame:[UIScreen mainScreen].bounds];
	face.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[root addSubview:face];
	_face = face;
	if (!animated) return;
	face.alpha = 0.0;
	[UIView animateWithDuration:0.3 animations:^{ face.alpha = 1.0; } completion:nil];
}

- (void)refreshContent {
	[_face refresh];
	if (!_stage.raised) return;
	[_stage updateClock];
	[_stage hold];
}

- (void)shiftContent {
	[_face shift];
	[_stage shift];
	[_paper moveBy:_stage.offset];
}


- (void)removeOverlay {
	BOOL visible = _state != AODStateCovered && gKeepPanelLit;
	gKeepPanelLit = NO;
	_state = AODStateIdle;
	_session++;
	[self stopTimers];
	[self stopSensors];
	[self endSaver];
	[self reportSessionAfter:2.0];  
	AODWindow *window = _window;
	AODPaperView *paper = _paper;
	_window = nil;
	_paper = nil;
	_face = nil;
	_sinkPending = NO;
	gWallpaperStays = NO;
	_stage.wallpaperEdge = P.wallpaperSink ? paper.edge : nil;
	_stage.wallpaperStays = visible && paper.stays && _stage.raised;
	if (visible) {
		BOOL circle = paper.circle && _stage.wallpaperStays;
		[paper riseWithin:circle ? kCircleOpen : P.wallpaperSink ? kReturnWithWallpaper : kReturnTime];
		
		
		if (_stage.wallpaperStays) window.windowLevel = _stage.coverLevel - 1.0;
		_leaving = window;
		
		[UIView animateWithDuration:circle ? 0.12 : _stage.wallpaperStays ? 0.3 : 0.2 delay:circle ? kCircleOpen - 0.05 : _stage.wallpaperStays ? 0.1 : 0.0 options:UIViewAnimationOptionCurveEaseInOut animations:^{
			window.alpha = 0.0;
		} completion:^(BOOL finished) {
			window.hidden = YES;
		}];
	} else {
		window.hidden = YES;
	}
	[_stage lowerForWake];
	_stage.wallpaperEdge = nil;
	gCircle.on = NO;
	[self releasePower];
	AODLog(@"trả lại màn hình khóa gốc");
}


- (void)stop:(NSString *)reason {
	if (_state == AODStateIdle || _state == AODStateClosing) return;
	if ([self systemIsOn]) return [self screenTurnedOn];
	if (_state == AODStatePending && !gKeepPanelLit) return [self cancelPending:reason];
	AODLog(@"tắt AOD: %@", reason);
	if (_state != AODStatePending) _restUntilWake = YES;  
	_state = AODStateClosing;
	[self stopTimers];
	[self stopSensors];
	[self endSaver];
	[self reportSessionAfter:0.0];  
	[self holdPower];  
	[self darkenPanelThen:^{
		self->_state = AODStateIdle;
		self->_window.hidden = YES;
		self->_window = nil;
		self->_paper = nil;
		self->_face = nil;
		self->_sinkPending = NO;
		gWallpaperStays = NO;
		[self->_stage lowerSilently];
		gCircle.on = NO;
		[self releasePower];
	}];
}

- (void)durationElapsed {
	[self stop:@"hết thời lượng"];
}

#pragma mark Tấm nền


- (void)keepPanelLit {
	_touchedPanel = YES;
	if (!_sinkPending) gPanelFactor = AODPanelFactor();  
	gKeepPanelLit = YES;
}



- (void)reclaimPanelForAWhile {
	
	BOOL quick = _sinkPending;
	NSArray *delays = quick ? @[@0.0, @0.01, @0.02, @0.03, @0.04, @0.05, @0.07, @0.1, @0.15, @0.2, @0.3] : @[@0.05, @0.15, @0.35];
	for (NSNumber *delay in delays) {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), quick ? dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0) : dispatch_get_main_queue(), ^{
			if (!quick || self->_sinkPending) AODReclaimPanel(gPanelFade);
		});
	}
}

- (void)lightPanelWithFade:(float)fade {
	if ([self systemIsOn]) return [self screenTurnedOn];
	[self keepPanelLit];
	AODPanelOn(gPanelFactor, fade);
}


- (void)darkenPanelThen:(dispatch_block_t)completion {
	_session++;
	_touchedPanel = YES;
	gKeepPanelLit = NO;
	AODSetPanelFactor(0.0f, 0.3f);
	[self after:0.45 run:^{
		if ([self systemIsOn]) return [self screenTurnedOn];
		Sys.setBlanked(true);
		if (completion) completion();
	}];
}



- (void)verifyPanel {
	if (_state != AODStateShowing) return;
	if ([self systemIsOn]) return [self screenTurnedOn];
	Sys.setBlanked(false);
	if (!Sys.getFactor) return;
	float factor = Sys.getFactor();
	AODLog(@"tấm nền: hệ số thực tế %.3f (mong muốn %.3f)", factor, gPanelFactor);
	if (factor > 0.0f || _relights >= 3) return;
	if (CFAbsoluteTimeGetCurrent() - _relitAt < 0.4) return;  
	_relitAt = CFAbsoluteTimeGetCurrent();
	if (++_relights >= 2 && Sys.setFactorSilently) {
		gUseSilentSetter = !gUseSilentSetter;
		AODLog(@"đổi sang hàm đặt độ sáng thứ %d", gUseSilentSetter ? 2 : 1);
	}
	[self lightPanelWithFade:0.0f];
	[self after:0.5 run:^{ [self verifyPanel]; }];
}

#pragma mark Đồng hồ và chống lưu ảnh



- (CFTimeInterval)clockStep {
	return P.pixelShift && P.shiftInterval < 60 ? P.shiftInterval : 60.0;
}

- (void)scheduleClock {
	CFAbsoluteTime now = CFAbsoluteTimeGetCurrent(), minute = floor(now / 60.0) * 60.0;
	CFTimeInterval step = [self clockStep];
	CFAbsoluteTime next = MIN(minute + 60.0, minute + (floor((now - minute) / step) + 1.0) * step);
	NSDate *fire = [NSDate dateWithTimeIntervalSinceReferenceDate:next + 0.05];
	[_clockTimer invalidate];
	_clockTimer = [[NSTimer alloc] initWithFireDate:fire interval:0 target:self selector:@selector(clockTick) userInfo:nil repeats:NO];
	_clockTimer.tolerance = 0.5;  
	[[NSRunLoop mainRunLoop] addTimer:_clockTimer forMode:NSRunLoopCommonModes];
}

- (void)clockTick {
	if (_state != AODStateShowing && _state != AODStateCovered) return;
	if ([self systemIsOn]) return [self screenTurnedOn];
	if (AODIsNight()) return [self stop:@"tới giờ nghỉ đêm"];
	if (_state == AODStateShowing) {
		[self startSaver];
		[self refreshContent];
		CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
		if (P.pixelShift && now - _lastShift >= P.shiftInterval - [self clockStep] / 2.0) {  
			_lastShift = now;
			[self shiftContent];
		}
		
		float wanted = AODPanelFactor();
		if (fabsf(wanted - gPanelFactor) > 0.1f * gPanelFactor || (Sys.getFactor && Sys.getFactor() <= 0.0f)) {
			[self lightPanelWithFade:1.0f];
		}
	}
	[self scheduleClock];
	[self keepProximityAwake];
	[self checkCover];  
}

- (void)batteryChanged {
	if (_state != AODStateShowing && _state != AODStateCovered) return;
	if (AODBatteryIsTooLow()) return [self stop:@"pin dưới 20%"];
	[_face refresh];
	if (!AODIsCharging()) return;
	_charged = YES;
	_steadySince = CFAbsoluteTimeGetCurrent();
	if (!_saverOn) return;
	_saverTried = NO;  
	[self endSaver];
}

#pragma mark Tiết kiệm pin


- (void)startSaver {
	if (_saverOn) {
		_saverSeen = AODLowPowerIsOn();
		if (_saverSeen) return;
		AODLog(@"iOS không giữ Chế độ nguồn điện thấp: thôi");
		return [self forgetSaver];
	}
	if (!P.saver || _saverTried || AODIsCharging() || !objc_getClass("_PMLowPowerMode")) return;
	if (CFAbsoluteTimeGetCurrent() - _steadySince < 60.0) return;
	_saverTried = YES;
	if (AODLowPowerIsOn()) return;  
	_saverOn = YES;
	_saverSeen = NO;
	AODLog(@"bật Chế độ nguồn điện thấp");
	AODSetLowPower(YES);
}


- (void)endSaver {
	[self endSaverTrying:5];
}

- (void)endSaverTrying:(NSInteger)tries {
	if (!_saverOn) return;
	AODSetLowPower(NO);
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), ^{
		if (!self->_saverOn) return;
		if (!AODLowPowerIsOn()) return [self forgetSaver];
		AODLog(@"iOS chưa tắt Chế độ nguồn điện thấp: %@", tries > 1 ? @"nhắc lại" : @"để lần sau");
		if (tries > 1) [self endSaverTrying:tries - 1];
	});
}


- (void)forgetSaver {
	_saverOn = NO;
	dispatch_async(AODSaverQueue(), ^{ AODStorePreference(@"saverOn", nil); });
}


- (void)lowPowerChanged {
	[self onMain:^{
		if (!self->_saverOn) return;
		if (AODLowPowerIsOn()) {
			self->_saverSeen = YES;
		} else if (self->_saverSeen) {
			AODLog(@"Chế độ nguồn điện thấp đã tắt");
			[self forgetSaver];
		}
	}];
}


- (void)reportSessionAfter:(NSTimeInterval)delay {
	if (_began.time <= 0) return;
	AODMeter began = _began, ended = AODReadMeter();
	BOOL charged = _charged;
	_began.time = 0;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		double seconds = ended.time - began.time, charge = AODBatteryCharge();
		double used = began.charge > 0.0 && charge > 0.0 ? began.charge - charge : -1.0;
		NSString *duration = AODDurationText(seconds);
		AODLog(@"phiên AOD: %@%@, pin %.0f%% -> %.0f%%, hao %@, SpringBoard dùng %.1f giây CPU và thức %llu lần", duration, charged ? @" (có sạc)" : @"",
			began.percent * 100.0f, ended.percent * 100.0f, used >= 0.0 ? [NSString stringWithFormat:@"%.0f mAh", used] : @"không rõ mAh",
			ended.cpu - began.cpu, (unsigned long long)(ended.wakeups - began.wakeups));

		
		if (seconds < 600.0 || charged || began.percent < 0.0f || ended.percent < 0.0f) return;
		long percent = lroundf((began.percent - ended.percent) * 100.0f);
		NSString *summary = [NSString stringWithFormat:@"%@, hao %@ pin", duration, percent > 0 ? [NSString stringWithFormat:@"%ld%%", percent] : @"chưa tới 1%"];
		
		if (used >= 10.0) summary = [summary stringByAppendingFormat:@" (%.0f mAh mỗi giờ)", used * 3600.0 / seconds];
		AODStorePreference(@"lastSession", summary);
	});
}

#pragma mark Túi quần / úp mặt


- (void)startSensors {
	if (!P.pocketMode) return;

	
	Class pocketManager = objc_getClass("CMPocketStateManager");
	Class pocketMonitor = objc_getClass("SBPocketStateMonitor");
	BOOL pocketAvailable = [pocketManager respondsToSelector:@selector(isPocketStateAvailable)] && [pocketManager isPocketStateAvailable];
	if (pocketAvailable && [pocketMonitor respondsToSelector:@selector(sharedInstance)]) {
		SBPocketStateMonitor *monitor = [pocketMonitor sharedInstance];
		if ([monitor respondsToSelector:@selector(addObserver:)] && [monitor respondsToSelector:@selector(removeObserver:)] && [monitor respondsToSelector:@selector(pocketState)]) {
			_pocketMonitor = monitor;
			[monitor addObserver:self];
		}
	}

	if (!_pocketMonitor) {
		
		[self startProximity];

		
		_motion = [CMMotionManager new];
		if (_motion.accelerometerAvailable) {
			_motion.accelerometerUpdateInterval = 4.0;
			[_motion startAccelerometerUpdates];
			_faceDownTimer = [NSTimer scheduledTimerWithTimeInterval:4.0 target:self selector:@selector(checkCover) userInfo:nil repeats:YES];
			_faceDownTimer.tolerance = 1.5;
		}
	}
	AODLog(@"Pocket Mode: iOS=%d tiệm cận=%d gia tốc=%d", _pocketMonitor != nil, _proximity != nil, _motion.accelerometerActive);
}

- (void)stopSensors {
	[_coverTimer invalidate];
	[_faceDownTimer invalidate];
	_coverTimer = _faceDownTimer = nil;
	[_motion stopAccelerometerUpdates];
	_motion = nil;
	[_pocketMonitor removeObserver:self];
	_pocketMonitor = nil;
	[self stopProximity];
}

- (void)pocketStateMonitor:(id)monitor pocketStateDidChangeFrom:(long long)oldState to:(long long)newState {
	dispatch_async(dispatch_get_main_queue(), ^{
		AODLog(@"trạng thái túi: %lld -> %lld", oldState, newState);
		[self checkCover];
	});
}

- (void)proximityChanged {
	dispatch_async(dispatch_get_main_queue(), ^{
		[self checkCover];
	});
}


- (NSString *)currentCover {
	if (_pocketMonitor) {
		long long state = [_pocketMonitor pocketState];
		BOOL covered = Sys.pocketStateIsObscured ? Sys.pocketStateIsObscured(state) : (state >= 1 && state <= 3);
		return covered ? [NSString stringWithFormat:@"túi=%lld", state] : nil;
	}
	if (_proximity && ([_proximity isObjectInProximity] || (Sys.objectNear && Sys.objectNear()))) return @"tiệm cận";
	return _motion.accelerometerData.acceleration.z > 0.80 ? @"úp mặt" : nil;
}


- (void)checkCover {
	if (_state != AODStateShowing && _state != AODStateCovered) return;
	if ([self systemIsOn]) return [self screenTurnedOn];
	if (![self currentCover]) {
		[_coverTimer invalidate];
		_coverTimer = nil;
		if (_state == AODStateCovered) [self uncover];
	} else if (_state == AODStateShowing && !_coverTimer) {
		_coverTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(coverHeld) userInfo:nil repeats:NO];
		_coverTimer.tolerance = 0.2;
	}
}

- (void)coverHeld {
	_coverTimer = nil;
	NSString *what = [self currentCover];
	if (_state != AODStateShowing || !what) return;
	if ([self systemIsOn]) return [self screenTurnedOn];
	AODLog(@"bị che: %@", what);
	[self cover];
}

- (void)cover {
	_state = AODStateCovered;
	[self sink];
	[_stage restWidgets];
	[self darkenPanelThen:nil];
	
	_napTimer = [NSTimer scheduledTimerWithTimeInterval:60.0 target:self selector:@selector(releasePower) userInfo:nil repeats:NO];
}

- (void)uncover {
	if (AODIsNight()) return [self stop:@"tới giờ nghỉ đêm"];
	_state = AODStateShowing;
	_session++;
	_relights = 0;
	_steadySince = CFAbsoluteTimeGetCurrent();
	[_napTimer invalidate];
	_napTimer = nil;
	[self holdPower];
	if (_stage.raised) [_stage keepWidgets];
	[self refreshContent];
	[self lightPanelWithFade:0.4f];
	[self after:1.0 run:^{ [self verifyPanel]; }];
	[self scheduleClock];
	AODLog(@"hết bị che, hiện lại AOD");
}

#pragma mark Cảm biến tiệm cận

- (void)startProximity {
	SpringBoard *app = (SpringBoard *)[UIApplication sharedApplication];
	if (!gProximityGuardInstalled || ![app respondsToSelector:@selector(proximitySensorManager)]) return;
	SBProximitySensorManager *manager = [app proximitySensorManager];
	if (![manager respondsToSelector:@selector(client:wantsProximityDetectionEnabled:)] || ![manager respondsToSelector:@selector(isObjectInProximity)]) return;
	_proximity = manager;
	[manager client:self wantsProximityDetectionEnabled:YES];
	[self keepProximityAwake];
}


- (void)keepProximityAwake {
	if (_proximity) [self setProximitySuspended:NO];
}

- (void)stopProximity {
	if (!_proximity) return;
	if (!AODScreenIsOn()) [self setProximitySuspended:YES];
	[_proximity client:self wantsProximityDetectionEnabled:NO];
	_proximity = nil;
}



- (void)setProximitySuspended:(BOOL)suspended {
	
	id assertion = AODObjectIvar(AODBacklight(), "_currentHIDUISensorModeAssertion") ?: AODObjectIvar(AODBacklight(), "_currentHIDUILockAssertion");
	if (!assertion) return;

	BOOL *flag = AODBoolIvar(assertion, "_suspendProximitySensor");
	SBHIDUISensorModeController *controller = AODObjectIvar(assertion, "_sensorModeController") ?: AODObjectIvar(assertion, "_HIDInterface");
	if (!flag || ![controller respondsToSelector:@selector(_reevaluateLockStateForSource:)]) return;
	if (*flag == suspended) return;
	*flag = suspended;
	[controller _reevaluateLockStateForSource:0];
}

#pragma mark Dọn dẹp và nguồn điện

- (void)stopTimers {
	[_clockTimer invalidate];
	[_stopTimer invalidate];
	[_napTimer invalidate];
	_clockTimer = _stopTimer = _napTimer = nil;
}

- (void)holdPower {
	if (_holdingPower) return;
	_holdingPower = IOPMAssertionCreateWithName(CFSTR("PreventUserIdleSystemSleep"), 255, CFSTR("com.aodx.tweak"), &_powerAssertion) == 0;
}

- (void)releasePower {
	if (!_holdingPower) return;
	IOPMAssertionRelease(_powerAssertion);
	_holdingPower = NO;
}

#pragma mark Lệnh từ app Cài đặt

- (void)preferencesChanged {
	AODLoadPreferences();
	if (!P.enabled) [self stop:@"đã tắt trong Cài đặt"];
	if (!P.saver) [self endSaver];
}

- (NSString *)report {
	struct utsname machine = {0};
	uname(&machine);
	NSMutableString *report = [NSMutableString stringWithFormat:@"Always On Screen " AOD_VERSION " " AOD_FLAVOR " - %s - iOS %@ - trạng thái %ld\n",
		machine.machine, [UIDevice currentDevice].systemVersion, (long)_state];
	[report appendFormat:@"API: blank=%d unblank=%d hệ số=%d/%d đọc=%d sáng=%d trạng thái=%d túi=%d tiệm cận=%d AOD gốc=%d nguồn thấp=%d\n",
		Sys.setBlanked != NULL, Sys.willUnblank != NULL, Sys.setFactor != NULL, Sys.setFactorSilently != NULL, Sys.getFactor != NULL,
		Sys.getBrightness != NULL, Sys.stateIsActive != NULL, Sys.pocketStateIsObscured != NULL, gProximityGuardInstalled, AODNativeIsSupported(), objc_getClass("_PMLowPowerMode") != Nil];
	[report appendFormat:@"Hình nền: làm mờ=%d mức mờ=%.0f sáng=%.0f%% chìm=%d hình tròn=%d đồng hồ ở %@\n", P.wallpaperBlur, P.wallpaperSoftness, P.wallpaperLight, P.wallpaperSink, P.wallpaperCircle, P.clockAbove ? @"trên" : @"dưới"];
	[report appendFormat:@"Cài đặt: bật=%d kiểu=%ld thông báo=%d sáng=%.0f%% thời lượng=%ld pin yếu=%d dịch=%d/%.0fpx/%lds túi=%d nguồn thấp=%d nghỉ đêm=%d/%ld-%ld giờ\n\n",
		P.enabled, (long)P.style, P.notifications, P.brightness, (long)P.duration, P.lowBatteryOff, P.pixelShift, P.shiftRange, (long)P.shiftInterval, P.pocketMode,
		P.saver, P.nightOff, (long)P.nightFrom, (long)P.nightTo];
	[report appendString:AODLogText()];
	[report appendFormat:@"\n\nMàn hình khóa lúc hiện AOD gần nhất:\n%@", [_stage layoutDescription]];
	return report;
}



- (void)sendReport {
	CFStringRef domain = (__bridge CFStringRef)kDomain;
	CFPreferencesSetAppValue(CFSTR("report"), (__bridge CFStringRef)[self report], domain);
	CFPreferencesAppSynchronize(domain);
	notify_post("com.aodx.tweak/reportready");
}

- (void)copyLog {
	[UIPasteboard generalPasteboard].string = [self report];
}

@end

#pragma mark - Hook

static void AODPreferencesNotification(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
	[[AODManager shared] preferencesChanged];
}

static void AODReportNotification(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
	[[AODManager shared] sendReport];
}

static void AODCopyLogNotification(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
	[[AODManager shared] copyLog];
}



#include <objc/message.h>
#if defined(__clang__)
#if __has_feature(objc_arc)
#define _LOGOS_SELF_TYPE_NORMAL __unsafe_unretained
#define _LOGOS_SELF_TYPE_INIT __attribute__((ns_consumed))
#define _LOGOS_SELF_CONST const
#define _LOGOS_RETURN_RETAINED __attribute__((ns_returns_retained))
#else
#define _LOGOS_SELF_TYPE_NORMAL
#define _LOGOS_SELF_TYPE_INIT
#define _LOGOS_SELF_CONST
#define _LOGOS_RETURN_RETAINED
#endif
#else
#define _LOGOS_SELF_TYPE_NORMAL
#define _LOGOS_SELF_TYPE_INIT
#define _LOGOS_SELF_CONST
#define _LOGOS_RETURN_RETAINED
#endif

__attribute__((unused)) static void _logos_register_hook(Class _class, SEL _cmd, IMP _new, IMP *_old) {
unsigned int _count, _i;
Class _searchedClass = _class;
Method *_methods;
while (_searchedClass) {
_methods = class_copyMethodList(_searchedClass, &_count);
for (_i = 0; _i < _count; _i++) {
if (method_getName(_methods[_i]) == _cmd) {
if (_class == _searchedClass) {
*_old = method_setImplementation(_methods[_i], _new);
} else {
*_old = method_getImplementation(_methods[_i]);
class_addMethod(_class, _cmd, _new, method_getTypeEncoding(_methods[_i]));
}
free(_methods);
return;
}
}
free(_methods);
_searchedClass = class_getSuperclass(_searchedClass);
}
}
@class MTMaterialView; @class CSComplicationContainerViewController; @class CSActivityItemViewController; @class SBBacklightPlatformProvider; @class SBBacklightController; @class BLSHBacklightOSInterfaceProvider; @class SpringBoard; @class SBDefaultProximityBacklightPolicy; @class MRUNowPlayingViewController; 



static Class _logos_superclass$BacklightBlank$BLSHBacklightOSInterfaceProvider; static void (*_logos_orig$BacklightBlank$BLSHBacklightOSInterfaceProvider$setCABlanked$)(_LOGOS_SELF_TYPE_NORMAL BLSHBacklightOSInterfaceProvider* _LOGOS_SELF_CONST, SEL, BOOL);

static void _logos_method$BacklightBlank$BLSHBacklightOSInterfaceProvider$setCABlanked$(_LOGOS_SELF_TYPE_NORMAL BLSHBacklightOSInterfaceProvider* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, BOOL blanked) {
	if (blanked && AODHoldBlank(self)) return;
	_logos_orig$BacklightBlank$BLSHBacklightOSInterfaceProvider$setCABlanked$(self, _cmd, blanked);
}



static Class _logos_superclass$BacklightMode$BLSHBacklightOSInterfaceProvider; static void (*_logos_orig$BacklightMode$BLSHBacklightOSInterfaceProvider$transitionToDisplayMode$withDuration$)(_LOGOS_SELF_TYPE_NORMAL BLSHBacklightOSInterfaceProvider* _LOGOS_SELF_CONST, SEL, long long, double);

static void _logos_method$BacklightMode$BLSHBacklightOSInterfaceProvider$transitionToDisplayMode$withDuration$(_LOGOS_SELF_TYPE_NORMAL BLSHBacklightOSInterfaceProvider* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, long long mode, double duration) {
	_logos_orig$BacklightMode$BLSHBacklightOSInterfaceProvider$transitionToDisplayMode$withDuration$(self, _cmd, mode, duration);
	AODDisplayModeChanged(mode, duration);
}



static Class _logos_superclass$QuickSleep$SBBacklightPlatformProvider; static double (*_logos_orig$QuickSleep$SBBacklightPlatformProvider$backlightFadeOutDuration)(_LOGOS_SELF_TYPE_NORMAL SBBacklightPlatformProvider* _LOGOS_SELF_CONST, SEL);

static double _logos_method$QuickSleep$SBBacklightPlatformProvider$backlightFadeOutDuration(_LOGOS_SELF_TYPE_NORMAL SBBacklightPlatformProvider* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd) {
	return AODSleepDuration(_logos_orig$QuickSleep$SBBacklightPlatformProvider$backlightFadeOutDuration(self, _cmd));
}




static Class _logos_superclass$Backlight15$SBBacklightController; static void (*_logos_orig$Backlight15$SBBacklightController$_animateBacklightToFactor$duration$source$silently$completion$)(_LOGOS_SELF_TYPE_NORMAL SBBacklightController* _LOGOS_SELF_CONST, SEL, float, double, long long, BOOL, id);

static void _logos_method$Backlight15$SBBacklightController$_animateBacklightToFactor$duration$source$silently$completion$(_LOGOS_SELF_TYPE_NORMAL SBBacklightController* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, float factor, double duration, long long source, BOOL silently, id completion) {
	BOOL off = factor <= 0.0f;
	float level = gKeepPanelLit ? gPanelFactor : 0.0f;
	if (off) [[AODManager shared] prepareForSleep];
	_logos_orig$Backlight15$SBBacklightController$_animateBacklightToFactor$duration$source$silently$completion$(self, _cmd, factor, off ? AODSleepDuration(duration) : duration, source, silently, completion);
	if (off) AODDisplayModeChanged(0, duration);
	else AODSkipWakeDip(factor, level);
}




static Class _logos_superclass$Widgets$CSComplicationContainerViewController; static void (*_logos_orig$Widgets$CSComplicationContainerViewController$setScreenOff$)(_LOGOS_SELF_TYPE_NORMAL CSComplicationContainerViewController* _LOGOS_SELF_CONST, SEL, BOOL);

static void _logos_method$Widgets$CSComplicationContainerViewController$setScreenOff$(_LOGOS_SELF_TYPE_NORMAL CSComplicationContainerViewController* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, BOOL off) {
	_logos_orig$Widgets$CSComplicationContainerViewController$setScreenOff$(self, _cmd, AODWidgetsShouldTurnOff(self, off));
}



static Class _logos_superclass$Music$MRUNowPlayingViewController; static void (*_logos_orig$Music$MRUNowPlayingViewController$setOnScreen$)(_LOGOS_SELF_TYPE_NORMAL MRUNowPlayingViewController* _LOGOS_SELF_CONST, SEL, BOOL);

static void _logos_method$Music$MRUNowPlayingViewController$setOnScreen$(_LOGOS_SELF_TYPE_NORMAL MRUNowPlayingViewController* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, BOOL onScreen) {
	_logos_orig$Music$MRUNowPlayingViewController$setOnScreen$(self, _cmd, !AODMusicShouldSleep(self, kMusicWantedOff, !onScreen));
}



static Class _logos_superclass$MusicDim$MRUNowPlayingViewController; static void (*_logos_orig$MusicDim$MRUNowPlayingViewController$setDimmed$)(_LOGOS_SELF_TYPE_NORMAL MRUNowPlayingViewController* _LOGOS_SELF_CONST, SEL, BOOL);

static void _logos_method$MusicDim$MRUNowPlayingViewController$setDimmed$(_LOGOS_SELF_TYPE_NORMAL MRUNowPlayingViewController* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, BOOL dimmed) {
	_logos_orig$MusicDim$MRUNowPlayingViewController$setDimmed$(self, _cmd, AODMusicShouldSleep(self, kMusicWantedDim, dimmed));
}



static Class _logos_superclass$Activities$CSActivityItemViewController; static void (*_logos_orig$Activities$CSActivityItemViewController$setScreenOn$)(_LOGOS_SELF_TYPE_NORMAL CSActivityItemViewController* _LOGOS_SELF_CONST, SEL, BOOL);

static void _logos_method$Activities$CSActivityItemViewController$setScreenOn$(_LOGOS_SELF_TYPE_NORMAL CSActivityItemViewController* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, BOOL on) {
	_logos_orig$Activities$CSActivityItemViewController$setScreenOn$(self, _cmd, AODActivityShouldStayOn(self, on));
}



static Class _logos_superclass$Cards$MTMaterialView; static void (*_logos_orig$Cards$MTMaterialView$didMoveToWindow)(_LOGOS_SELF_TYPE_NORMAL MTMaterialView* _LOGOS_SELF_CONST, SEL);static void (*_logos_orig$Cards$MTMaterialView$layoutSubviews)(_LOGOS_SELF_TYPE_NORMAL MTMaterialView* _LOGOS_SELF_CONST, SEL);

static void _logos_method$Cards$MTMaterialView$didMoveToWindow(_LOGOS_SELF_TYPE_NORMAL MTMaterialView* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd) {
	_logos_orig$Cards$MTMaterialView$didMoveToWindow(self, _cmd);
	AODCardsChanged();
}
static void _logos_method$Cards$MTMaterialView$layoutSubviews(_LOGOS_SELF_TYPE_NORMAL MTMaterialView* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd) {
	_logos_orig$Cards$MTMaterialView$layoutSubviews(self, _cmd);
	AODCardsChanged();
}




static int AODInstallMusicHook(void) {
	if (objc_getClass("MTMaterialView")) {Class _logos_class$Cards$MTMaterialView = objc_getClass("MTMaterialView"); _logos_superclass$Cards$MTMaterialView = class_getSuperclass(_logos_class$Cards$MTMaterialView); { _logos_register_hook(_logos_class$Cards$MTMaterialView, @selector(didMoveToWindow), (IMP)&_logos_method$Cards$MTMaterialView$didMoveToWindow, (IMP *)&_logos_orig$Cards$MTMaterialView$didMoveToWindow);}{ _logos_register_hook(_logos_class$Cards$MTMaterialView, @selector(layoutSubviews), (IMP)&_logos_method$Cards$MTMaterialView$layoutSubviews, (IMP *)&_logos_orig$Cards$MTMaterialView$layoutSubviews);}}
	Class player = objc_getClass("MRUNowPlayingViewController");
	int count = 0;
	if (player && class_getInstanceMethod(player, @selector(setOnScreen:))) {
		{Class _logos_class$Music$MRUNowPlayingViewController = objc_getClass("MRUNowPlayingViewController"); _logos_superclass$Music$MRUNowPlayingViewController = class_getSuperclass(_logos_class$Music$MRUNowPlayingViewController); { _logos_register_hook(_logos_class$Music$MRUNowPlayingViewController, @selector(setOnScreen:), (IMP)&_logos_method$Music$MRUNowPlayingViewController$setOnScreen$, (IMP *)&_logos_orig$Music$MRUNowPlayingViewController$setOnScreen$);}}
		count++;
	}
	if (player && class_getInstanceMethod(player, @selector(setDimmed:))) {
		{Class _logos_class$MusicDim$MRUNowPlayingViewController = objc_getClass("MRUNowPlayingViewController"); _logos_superclass$MusicDim$MRUNowPlayingViewController = class_getSuperclass(_logos_class$MusicDim$MRUNowPlayingViewController); { _logos_register_hook(_logos_class$MusicDim$MRUNowPlayingViewController, @selector(setDimmed:), (IMP)&_logos_method$MusicDim$MRUNowPlayingViewController$setDimmed$, (IMP *)&_logos_orig$MusicDim$MRUNowPlayingViewController$setDimmed$);}}
		count++;
	}
	Class activity = objc_getClass("CSActivityItemViewController");
	if (activity && class_getInstanceMethod(activity, @selector(setScreenOn:))) {
		{Class _logos_class$Activities$CSActivityItemViewController = objc_getClass("CSActivityItemViewController"); _logos_superclass$Activities$CSActivityItemViewController = class_getSuperclass(_logos_class$Activities$CSActivityItemViewController); { _logos_register_hook(_logos_class$Activities$CSActivityItemViewController, @selector(setScreenOn:), (IMP)&_logos_method$Activities$CSActivityItemViewController$setScreenOn$, (IMP *)&_logos_orig$Activities$CSActivityItemViewController$setScreenOn$);}}
		count++;
	}
	return count;
}

static BOOL AODInstallWidgetHook(void) {
	Class container = objc_getClass("CSComplicationContainerViewController");
	if (!container || !class_getInstanceMethod(container, @selector(setScreenOff:))) return NO;
	{Class _logos_class$Widgets$CSComplicationContainerViewController = objc_getClass("CSComplicationContainerViewController"); _logos_superclass$Widgets$CSComplicationContainerViewController = class_getSuperclass(_logos_class$Widgets$CSComplicationContainerViewController); { _logos_register_hook(_logos_class$Widgets$CSComplicationContainerViewController, @selector(setScreenOff:), (IMP)&_logos_method$Widgets$CSComplicationContainerViewController$setScreenOff$, (IMP *)&_logos_orig$Widgets$CSComplicationContainerViewController$setScreenOff$);}}
	return YES;
}


static BOOL AODHookFunction(const char *name, void *replacement, void **original) {
	void (*hook)(void *symbol, void *replacement, void **original) = dlsym(RTLD_DEFAULT, "MSHookFunction");
	void *symbol = dlsym(RTLD_DEFAULT, name);
	if (!hook || !symbol) return NO;
	hook(symbol, replacement, original);
	return *original != NULL;
}


static NSString *AODInstallBacklightHooks(BOOL *seamless) {
	Class provider = objc_getClass("BLSHBacklightOSInterfaceProvider"), controller = objc_getClass("SBBacklightController");
	if (provider) {
		BOOL blank = class_getInstanceMethod(provider, @selector(setCABlanked:)) != NULL;
		BOOL mode = class_getInstanceMethod(provider, @selector(transitionToDisplayMode:withDuration:)) != NULL;
		Class platform = objc_getClass("SBBacklightPlatformProvider");
		BOOL quick = platform && class_getInstanceMethod(platform, @selector(backlightFadeOutDuration)) != NULL;
		if (blank) {Class _logos_class$BacklightBlank$BLSHBacklightOSInterfaceProvider = objc_getClass("BLSHBacklightOSInterfaceProvider"); _logos_superclass$BacklightBlank$BLSHBacklightOSInterfaceProvider = class_getSuperclass(_logos_class$BacklightBlank$BLSHBacklightOSInterfaceProvider); { _logos_register_hook(_logos_class$BacklightBlank$BLSHBacklightOSInterfaceProvider, @selector(setCABlanked:), (IMP)&_logos_method$BacklightBlank$BLSHBacklightOSInterfaceProvider$setCABlanked$, (IMP *)&_logos_orig$BacklightBlank$BLSHBacklightOSInterfaceProvider$setCABlanked$);}}
		if (mode) {Class _logos_class$BacklightMode$BLSHBacklightOSInterfaceProvider = objc_getClass("BLSHBacklightOSInterfaceProvider"); _logos_superclass$BacklightMode$BLSHBacklightOSInterfaceProvider = class_getSuperclass(_logos_class$BacklightMode$BLSHBacklightOSInterfaceProvider); { _logos_register_hook(_logos_class$BacklightMode$BLSHBacklightOSInterfaceProvider, @selector(transitionToDisplayMode:withDuration:), (IMP)&_logos_method$BacklightMode$BLSHBacklightOSInterfaceProvider$transitionToDisplayMode$withDuration$, (IMP *)&_logos_orig$BacklightMode$BLSHBacklightOSInterfaceProvider$transitionToDisplayMode$withDuration$);}}
		if (quick) {Class _logos_class$QuickSleep$SBBacklightPlatformProvider = objc_getClass("SBBacklightPlatformProvider"); _logos_superclass$QuickSleep$SBBacklightPlatformProvider = class_getSuperclass(_logos_class$QuickSleep$SBBacklightPlatformProvider); { _logos_register_hook(_logos_class$QuickSleep$SBBacklightPlatformProvider, @selector(backlightFadeOutDuration), (IMP)&_logos_method$QuickSleep$SBBacklightPlatformProvider$backlightFadeOutDuration, (IMP *)&_logos_orig$QuickSleep$SBBacklightPlatformProvider$backlightFadeOutDuration);}}
		*seamless = blank && mode;
		return [NSString stringWithFormat:@"%d/%d/%d", blank, mode, quick];
	}

	BOOL animate = class_getInstanceMethod(controller, @selector(_animateBacklightToFactor:duration:source:silently:completion:)) != NULL;
	BOOL blank = animate && AODHookFunction("BKSDisplayServicesSetScreenBlanked", (void *)AODBlankFromSystem, (void **)&gSystemSetBlanked);
	if (animate) {Class _logos_class$Backlight15$SBBacklightController = objc_getClass("SBBacklightController"); _logos_superclass$Backlight15$SBBacklightController = class_getSuperclass(_logos_class$Backlight15$SBBacklightController); { _logos_register_hook(_logos_class$Backlight15$SBBacklightController, @selector(_animateBacklightToFactor:duration:source:silently:completion:), (IMP)&_logos_method$Backlight15$SBBacklightController$_animateBacklightToFactor$duration$source$silently$completion$, (IMP *)&_logos_orig$Backlight15$SBBacklightController$_animateBacklightToFactor$duration$source$silently$completion$);}}
	if (blank) Sys.setBlanked = gSystemSetBlanked;  
	gWallpaperVanishes = YES;
	gSinkTime = 0.2;  
	*seamless = blank;
	return [NSString stringWithFormat:@"%d/%d kiểu iOS 15", blank, animate];
}

static Class _logos_superclass$Core$SpringBoard; static void (*_logos_orig$Core$SpringBoard$applicationDidFinishLaunching$)(_LOGOS_SELF_TYPE_NORMAL SpringBoard* _LOGOS_SELF_CONST, SEL, id);static Class _logos_superclass$Core$SBBacklightController; static void (*_logos_orig$Core$SBBacklightController$turnOnScreenFullyWithBacklightSource$)(_LOGOS_SELF_TYPE_NORMAL SBBacklightController* _LOGOS_SELF_CONST, SEL, long long);



static void _logos_method$Core$SpringBoard$applicationDidFinishLaunching$(_LOGOS_SELF_TYPE_NORMAL SpringBoard* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, id application) {
	_logos_orig$Core$SpringBoard$applicationDidFinishLaunching$(self, _cmd, application);
	dispatch_async(dispatch_get_main_queue(), ^{
		[[AODManager shared] start];
	});
}





static void _logos_method$Core$SBBacklightController$turnOnScreenFullyWithBacklightSource$(_LOGOS_SELF_TYPE_NORMAL SBBacklightController* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, long long source) {
	_logos_orig$Core$SBBacklightController$turnOnScreenFullyWithBacklightSource$(self, _cmd, source);
	[[AODManager shared] checkWake];
}






static Class _logos_superclass$ProximityGuard$SBDefaultProximityBacklightPolicy; static void (*_logos_orig$ProximityGuard$SBDefaultProximityBacklightPolicy$proximitySensorManager$objectWithinProximityDidChange$)(_LOGOS_SELF_TYPE_NORMAL SBDefaultProximityBacklightPolicy* _LOGOS_SELF_CONST, SEL, id, BOOL);



static void _logos_method$ProximityGuard$SBDefaultProximityBacklightPolicy$proximitySensorManager$objectWithinProximityDidChange$(_LOGOS_SELF_TYPE_NORMAL SBDefaultProximityBacklightPolicy* _LOGOS_SELF_CONST __unused self, SEL __unused _cmd, id manager, BOOL near) {
	if ([AODManager shared].ownsProximity) return [[AODManager shared] proximityChanged];
	_logos_orig$ProximityGuard$SBDefaultProximityBacklightPolicy$proximitySensorManager$objectWithinProximityDidChange$(self, _cmd, manager, near);
}





static __attribute__((constructor)) void _logosLocalCtor_7ed247d0(int __attribute__((__unused__)) argc, char __attribute__((__unused__)) **argv, char __attribute__((__unused__)) **envp) { if (![[NSProcessInfo processInfo].processName isEqualToString:@"SpringBoard"]) return;
	@autoreleasepool {
		NSOperatingSystemVersion iOS15 = {15, 0, 0};
		if (![[NSProcessInfo processInfo] isOperatingSystemAtLeastVersion:iOS15]) return;

		{Class _logos_class$Core$SpringBoard = objc_getClass("SpringBoard"); _logos_superclass$Core$SpringBoard = class_getSuperclass(_logos_class$Core$SpringBoard); { _logos_register_hook(_logos_class$Core$SpringBoard, @selector(applicationDidFinishLaunching:), (IMP)&_logos_method$Core$SpringBoard$applicationDidFinishLaunching$, (IMP *)&_logos_orig$Core$SpringBoard$applicationDidFinishLaunching$);}Class _logos_class$Core$SBBacklightController = objc_getClass("SBBacklightController"); _logos_superclass$Core$SBBacklightController = class_getSuperclass(_logos_class$Core$SBBacklightController); { _logos_register_hook(_logos_class$Core$SBBacklightController, @selector(turnOnScreenFullyWithBacklightSource:), (IMP)&_logos_method$Core$SBBacklightController$turnOnScreenFullyWithBacklightSource$, (IMP *)&_logos_orig$Core$SBBacklightController$turnOnScreenFullyWithBacklightSource$);}}

		Class policy = objc_getClass("SBDefaultProximityBacklightPolicy");
		if (policy && class_getInstanceMethod(policy, @selector(proximitySensorManager:objectWithinProximityDidChange:))) {
			{Class _logos_class$ProximityGuard$SBDefaultProximityBacklightPolicy = objc_getClass("SBDefaultProximityBacklightPolicy"); _logos_superclass$ProximityGuard$SBDefaultProximityBacklightPolicy = class_getSuperclass(_logos_class$ProximityGuard$SBDefaultProximityBacklightPolicy); { _logos_register_hook(_logos_class$ProximityGuard$SBDefaultProximityBacklightPolicy, @selector(proximitySensorManager:objectWithinProximityDidChange:), (IMP)&_logos_method$ProximityGuard$SBDefaultProximityBacklightPolicy$proximitySensorManager$objectWithinProximityDidChange$, (IMP *)&_logos_orig$ProximityGuard$SBDefaultProximityBacklightPolicy$proximitySensorManager$objectWithinProximityDidChange$);}}
			gProximityGuardInstalled = YES;
		}

		CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
		CFNotificationCenterAddObserver(darwin, NULL, AODPreferencesNotification, CFSTR("com.aodx.tweak/reload"), NULL, CFNotificationSuspensionBehaviorCoalesce);
		CFNotificationCenterAddObserver(darwin, NULL, AODReportNotification, CFSTR("com.aodx.tweak/report"), NULL, CFNotificationSuspensionBehaviorCoalesce);
		CFNotificationCenterAddObserver(darwin, NULL, AODCopyLogNotification, CFSTR("com.aodx.tweak/copylog"), NULL, CFNotificationSuspensionBehaviorCoalesce);
	}
}
