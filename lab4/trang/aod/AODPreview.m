#import "AODPreview.h"
#import "AODCircle.h"
#import <Accelerate/Accelerate.h>

#pragma mark - Màu

static UIColor *AODHex(uint32_t rgb) {
	return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1.0];
}

static UIColor *AODPair(uint32_t light, uint32_t dark) {
	return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
		return AODHex(traits.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light);
	}];
}

UIColor *AODSeaPage(void)    { return AODPair(0xDCF0FA, 0x08202F); }
UIColor *AODSeaCell(void)    { return AODPair(0xFAFDFF, 0x12324A); }
UIColor *AODSeaAccent(void)  { return AODPair(0x1B86C0, 0x3FA9DC); }
UIColor *AODSeaText(void)    { return AODPair(0x0F3B57, 0xDDF1FC); }
UIColor *AODSeaSubtext(void) { return AODPair(0x3F667E, 0x9CC3D8); }
UIColor *AODSeaHigh(void)    { return AODPair(0xB4DFF4, 0x0C3550); }
static UIColor *AODSeaMid(void)  { return AODPair(0xC8E8F7, 0x0A2B41); }   // lớp sóng lót
static UIColor *AODSeaStrong(void) { return AODPair(0x1676AD, 0x4DB3E4); }  // nút đang nổi bật
static UIColor *AODOnStrong(void)  { return AODPair(0xFFFFFF, 0x06202F); }  // chữ trên nút đó
static UIColor *AODSeaTile(void)   { return AODPair(0xFAFDFF, 0x1B4D70); }

static UIFont *AODFont(CGFloat size, UIFontWeight weight, CGFloat maximum) {
	return [[UIFontMetrics defaultMetrics] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:size weight:weight] maximumPointSize:maximum];
}

// iOS 15 chưa có widget trên màn hình khóa.
static BOOL AODHasWidgets(void) {
	return [[NSProcessInfo processInfo] isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){16, 0, 0}];
}

static UIImage *AODSymbol(NSString *name, CGFloat size, UIImageSymbolWeight weight) {
	return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
}

#pragma mark - Cài đặt đang mô phỏng

typedef struct {
	BOOL enabled, notifications, sink, blur, circle, clockAbove, lowBatteryOff, saver, nightOff, pixelShift, pocketMode;
	NSInteger style, timeFormat, duration, nightFrom, nightTo, shiftInterval;
	float softness, wallpaperLight, brightness, shiftRange;
} AODValues;

typedef NS_ENUM(NSInteger, AODScene) { AODSceneNone = -1, AODSceneBattery, AODSceneNight, AODSceneCovered };
typedef NS_ENUM(NSInteger, AODScreen) { AODScreenAwake, AODScreenShowing, AODScreenOff };

static const CGFloat kZoom = 0.97;  // cùng mức lùi với tweak

#pragma mark - Điện thoại

@interface AODPhoneView : UIView
@property (nonatomic) AODValues values;
@property (nonatomic) float batteryLevel;
@property (nonatomic) BOOL powerSaving;
@property (nonatomic, strong) NSDate *now;
- (instancetype)initWithHeight:(CGFloat)height;
- (void)show:(AODScreen)screen duration:(NSTimeInterval)duration;
- (void)shiftBy:(CGPoint)pixels;
- (void)pressSideButton;
@end

@implementation AODPhoneView {
	CGFloat _unit;  // 1 điểm trên máy thật dài chừng này trong hình
	UIView *_sideButton, *_screen, *_shade, *_dim, *_clock, *_face, *_cards, *_corners;
	UIImageView *_sharp, *_soft;
	UIView *_paper;           // khung chứa hai ảnh trên, che bằng mặt nạ tròn
	CAGradientLayer *_mask;
	BOOL _round;              // đang thu trong hình tròn
	UILabel *_time, *_date, *_faceTime, *_faceDate, *_faceBattery, *_statusBattery;
	UIImageView *_faceBatteryIcon, *_statusIcon;
	CAShapeLayer *_ring;
	NSMutableArray<UIView *> *_cardViews;
	UIImage *_wallpaper;
	float _renderedSoftness;
	NSDateFormatter *_lockFormatter, *_faceFormatter, *_dateFormatter;
	CGPoint _shift;
	AODScreen _shown;
}

- (instancetype)initWithHeight:(CGFloat)height {
	CGFloat unit = height / 840.0, width = round(403.0 * unit);
	if (!(self = [super initWithFrame:CGRectMake(0, 0, width, height)])) return nil;
	_unit = unit;
	_renderedSoftness = -1.0f;
	_batteryLevel = 0.8f;
	NSLocale *locale = [NSLocale autoupdatingCurrentLocale];
	_dateFormatter = [NSDateFormatter new];
	_dateFormatter.locale = locale;
	[_dateFormatter setLocalizedDateFormatFromTemplate:@"EEEEdMMMM"];
	_lockFormatter = [NSDateFormatter new];
	_lockFormatter.locale = locale;
	_lockFormatter.dateFormat = [self phoneUses12Hour] ? @"h:mm" : @"HH:mm";
	_faceFormatter = [NSDateFormatter new];
	_faceFormatter.locale = locale;
	[self buildBody];
	[self buildScreen];
	self.isAccessibilityElement = YES;
	return self;
}

- (BOOL)phoneUses12Hour {
	NSString *pattern = [NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:[NSLocale autoupdatingCurrentLocale]];
	return [pattern rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"abB"]].location != NSNotFound;
}

- (CGRect)rectWithX:(CGFloat)x y:(CGFloat)y width:(CGFloat)width height:(CGFloat)height {
	return CGRectMake(x * _unit, y * _unit, width * _unit, height * _unit);
}

- (UILabel *)labelWithSize:(CGFloat)size weight:(UIFontWeight)weight alpha:(CGFloat)alpha in:(UIView *)parent {
	UILabel *label = [UILabel new];
	label.font = [UIFont monospacedDigitSystemFontOfSize:size * _unit weight:weight];
	label.textColor = [UIColor colorWithWhite:1.0 alpha:alpha];
	label.textAlignment = NSTextAlignmentCenter;
	[parent addSubview:label];
	return label;
}

- (UIImageView *)icon:(NSString *)name size:(CGFloat)size alpha:(CGFloat)alpha in:(UIView *)parent {
	UIImageView *view = [[UIImageView alloc] initWithImage:AODSymbol(name, size * _unit, UIImageSymbolWeightRegular)];
	view.contentMode = UIViewContentModeCenter;
	view.tintColor = [UIColor colorWithWhite:1.0 alpha:alpha];
	[parent addSubview:view];
	return view;
}

- (void)buildBody {
	CGFloat edge = 14.0 * _unit;
	_sideButton = [[UIView alloc] initWithFrame:CGRectMake(self.bounds.size.width - 1.0, 226.0 * _unit, 3.0, 92.0 * _unit)];
	_sideButton.backgroundColor = AODPair(0x35495A, 0x5B7A90);
	_sideButton.layer.cornerRadius = 1.5;
	[self addSubview:_sideButton];
	for (NSNumber *y in @[@170, @226, @300]) {  // nút gạt rung và hai nút âm lượng
		UIView *button = [[UIView alloc] initWithFrame:CGRectMake(-1.5, y.doubleValue * _unit, 3.0, (y.intValue == 170 ? 30.0 : 58.0) * _unit)];
		button.backgroundColor = _sideButton.backgroundColor;
		button.layer.cornerRadius = 1.0;
		[self addSubview:button];
	}
	UIView *body = [[UIView alloc] initWithFrame:self.bounds];
	body.backgroundColor = AODHex(0x0E141A);
	body.layer.cornerRadius = 58.0 * _unit;
	body.layer.cornerCurve = kCACornerCurveContinuous;
	body.layer.borderWidth = 1.5;
	body.layer.borderColor = AODHex(0x4A6173).CGColor;
	[self addSubview:body];
	self.layer.shadowColor = AODHex(0x0A3A58).CGColor;
	self.layer.shadowOpacity = 0.28;
	self.layer.shadowRadius = 9.0;
	self.layer.shadowOffset = CGSizeMake(0, 5);
	self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:58.0 * _unit].CGPath;

	_screen = [[UIView alloc] initWithFrame:CGRectInset(self.bounds, edge, edge)];
	_screen.backgroundColor = [UIColor blackColor];
	_screen.clipsToBounds = YES;
	_screen.layer.cornerRadius = 45.0 * _unit;
	_screen.layer.cornerCurve = kCACornerCurveContinuous;
	[self addSubview:_screen];
}

- (void)buildScreen {
	CGFloat width = _screen.bounds.size.width / _unit;
	// Hình nền rộng hơn màn hình một chút để lúc lùi lại không hở mép.
	CGRect paper = CGRectInset(_screen.bounds, -24.0 * _unit, -24.0 * _unit);
	_wallpaper = [self paintWallpaper:paper.size];
	_sharp = [[UIImageView alloc] initWithImage:_wallpaper];
	_sharp.frame = paper;
	_paper = [[UIView alloc] initWithFrame:_screen.bounds];
	_mask = AODNewCircleMask(_paper.bounds);
	_paper.layer.mask = _mask;
	CGPoint middle = CGPointMake(CGRectGetMidX(_screen.bounds), CGRectGetMidY(_screen.bounds));
	AODSetCircleMask(_mask, middle, AODCircleCovering(middle, _screen.bounds.size), 0.1, 0.0, nil);
	[_screen addSubview:_paper];
	[_paper addSubview:_sharp];
	_soft = [[UIImageView alloc] initWithFrame:paper];
	_soft.alpha = 0.0;
	[_paper addSubview:_soft];
	_shade = [[UIView alloc] initWithFrame:_screen.bounds];
	_shade.backgroundColor = [UIColor blackColor];
	_shade.alpha = 0.0;
	[_screen addSubview:_shade];

	_clock = [[UIView alloc] initWithFrame:_screen.bounds];
	[_screen addSubview:_clock];
	BOOL modern = AODHasWidgets();
	_date = [self labelWithSize:21 weight:modern ? UIFontWeightMedium : UIFontWeightRegular alpha:0.95 in:_clock];
	_time = [self labelWithSize:modern ? 96 : 84 weight:modern ? UIFontWeightSemibold : UIFontWeightThin alpha:1.0 in:_clock];
	_date.frame = [self rectWithX:0 y:modern ? 88 : 196 width:width height:26];
	_time.frame = [self rectWithX:0 y:modern ? 112 : 100 width:width height:100];
	if (modern) [self buildWidgets:width];

	_cards = [[UIView alloc] initWithFrame:_screen.bounds];
	[_screen addSubview:_cards];
	_cardViews = [NSMutableArray array];
	[self buildMusicCard:width];
	[self buildNotification:width];

	_corners = [[UIView alloc] initWithFrame:_screen.bounds];
	[_screen addSubview:_corners];
	for (NSInteger side = 0; side < 2; side++) {
		UIView *circle = [[UIView alloc] initWithFrame:[self rectWithX:side ? width - 96 : 46 y:704 width:50 height:50]];
		circle.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.32];
		circle.layer.cornerRadius = 25.0 * _unit;
		[_corners addSubview:circle];
		[self icon:side ? @"camera.fill" : @"flashlight.off.fill" size:20 alpha:1.0 in:circle].frame = circle.bounds;
	}
	UIView *indicator = [[UIView alloc] initWithFrame:[self rectWithX:(width - 134) / 2.0 y:797 width:134 height:5]];
	indicator.backgroundColor = [UIColor whiteColor];
	indicator.layer.cornerRadius = 2.5 * _unit;
	[_corners addSubview:indicator];
	_statusIcon = [self icon:@"battery.75" size:17 alpha:1.0 in:_corners];
	_statusIcon.frame = [self rectWithX:width - 50 y:14 width:32 height:18];
	_statusBattery = [self labelWithSize:15 weight:UIFontWeightSemibold alpha:1.0 in:_corners];
	_statusBattery.frame = [self rectWithX:width - 86 y:14 width:38 height:18];
	_statusBattery.textAlignment = NSTextAlignmentRight;

	[self buildMinimalFace:width];

	_dim = [[UIView alloc] initWithFrame:_screen.bounds];
	_dim.backgroundColor = [UIColor blackColor];
	_dim.alpha = 0.0;
	[_screen addSubview:_dim];

	UIView *notch = [[UIView alloc] initWithFrame:[self rectWithX:(width - 168) / 2.0 y:-20 width:168 height:48]];
	notch.backgroundColor = AODHex(0x0E141A);
	notch.layer.cornerRadius = 19.0 * _unit;
	notch.layer.cornerCurve = kCACornerCurveContinuous;
	[_screen addSubview:notch];
}

// Vòng pin và một ô lịch, như hàng widget dưới đồng hồ của iOS 16.
- (void)buildWidgets:(CGFloat)width {
	CGFloat left = (width - 240.0) / 2.0;
	UIView *gauge = [[UIView alloc] initWithFrame:[self rectWithX:left y:226 width:64 height:64]];
	[_clock addSubview:gauge];
	gauge.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
	gauge.layer.cornerRadius = 32.0 * _unit;
	UIBezierPath *circle = [UIBezierPath bezierPathWithArcCenter:CGPointMake(32.0 * _unit, 32.0 * _unit) radius:26.0 * _unit startAngle:-M_PI_2 endAngle:1.5 * M_PI clockwise:YES];
	_ring = [CAShapeLayer layer];
	_ring.path = circle.CGPath;
	_ring.fillColor = nil;
	_ring.strokeColor = [UIColor whiteColor].CGColor;
	_ring.lineWidth = 6.0 * _unit;
	_ring.lineCap = kCALineCapRound;
	[gauge.layer addSublayer:_ring];
	[self icon:@"bolt.fill" size:20 alpha:0.95 in:gauge].frame = gauge.bounds;

	UILabel *title = [self labelWithSize:17 weight:UIFontWeightSemibold alpha:0.95 in:_clock];
	title.text = @"Cà phê sáng";
	title.textAlignment = NSTextAlignmentLeft;
	title.frame = [self rectWithX:left + 90 y:232 width:170 height:22];
	UILabel *hour = [self labelWithSize:16 weight:UIFontWeightRegular alpha:0.75 in:_clock];
	hour.text = @"8:00 đến 9:00";
	hour.textAlignment = NSTextAlignmentLeft;
	hour.frame = [self rectWithX:left + 90 y:257 width:170 height:22];
	UIView *bar = [[UIView alloc] initWithFrame:[self rectWithX:left + 79 y:234 width:4 height:44]];
	bar.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.6];
	bar.layer.cornerRadius = 2.0 * _unit;
	[_clock addSubview:bar];
}

- (UIView *)cardAt:(CGRect)frame {
	UIView *card = [[UIView alloc] initWithFrame:frame];
	card.layer.cornerRadius = 22.0 * _unit;
	card.layer.cornerCurve = kCACornerCurveContinuous;
	card.layer.borderWidth = 0.5;
	card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
	[_cards addSubview:card];
	[_cardViews addObject:card];
	return card;
}

- (void)buildMusicCard:(CGFloat)width {
	CGFloat inner = width - 20.0;
	UIView *card = [self cardAt:[self rectWithX:10 y:462 width:inner height:134]];
	UIView *cover = [[UIView alloc] initWithFrame:[self rectWithX:14 y:14 width:50 height:50]];
	cover.backgroundColor = AODHex(0xF29B5B);
	cover.layer.cornerRadius = 8.0 * _unit;
	[card addSubview:cover];
	[self icon:@"music.note" size:24 alpha:1.0 in:cover].frame = cover.bounds;
	UILabel *song = [self labelWithSize:18 weight:UIFontWeightSemibold alpha:1.0 in:card];
	song.text = @"Sóng xa bờ";
	song.textAlignment = NSTextAlignmentLeft;
	song.frame = [self rectWithX:76 y:17 width:220 height:22];
	UILabel *artist = [self labelWithSize:16 weight:UIFontWeightRegular alpha:0.75 in:card];
	artist.text = @"Bài hát thử";
	artist.textAlignment = NSTextAlignmentLeft;
	artist.frame = [self rectWithX:76 y:39 width:220 height:22];
	UIView *track = [[UIView alloc] initWithFrame:[self rectWithX:16 y:79 width:inner - 32 height:5]];
	track.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.3];
	track.layer.cornerRadius = 2.5 * _unit;
	[card addSubview:track];
	UIView *played = [[UIView alloc] initWithFrame:[self rectWithX:16 y:79 width:(inner - 32) * 0.38 height:5]];
	played.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.95];
	played.layer.cornerRadius = 2.5 * _unit;
	[card addSubview:played];
	NSArray<NSString *> *names = @[@"backward.fill", @"pause.fill", @"forward.fill"];
	for (NSInteger i = 0; i < 3; i++) {
		[self icon:names[i] size:i == 1 ? 26 : 21 alpha:1.0 in:card].frame = [self rectWithX:inner / 2.0 - 24 + (i - 1) * 84 y:92 width:48 height:34];
	}
}

- (void)buildNotification:(CGFloat)width {
	UIView *card = [self cardAt:[self rectWithX:10 y:606 width:width - 20 height:72]];
	UIView *app = [[UIView alloc] initWithFrame:[self rectWithX:13 y:16 width:40 height:40]];
	app.backgroundColor = AODHex(0x34B56A);
	app.layer.cornerRadius = 10.0 * _unit;
	[card addSubview:app];
	[self icon:@"bubble.left.fill" size:20 alpha:1.0 in:app].frame = app.bounds;
	UILabel *title = [self labelWithSize:17 weight:UIFontWeightSemibold alpha:1.0 in:card];
	title.text = @"Tin nhắn mới";
	title.textAlignment = NSTextAlignmentLeft;
	title.frame = [self rectWithX:64 y:14 width:200 height:22];
	UILabel *text = [self labelWithSize:16 weight:UIFontWeightRegular alpha:0.85 in:card];
	text.text = @"Chiều nay đi biển không?";
	text.textAlignment = NSTextAlignmentLeft;
	text.frame = [self rectWithX:64 y:36 width:260 height:22];
}

// Mặt đồng hồ Tối giản: cùng cỡ chữ, cùng vị trí với mặt thật của tweak.
- (void)buildMinimalFace:(CGFloat)width {
	_face = [[UIView alloc] initWithFrame:_screen.bounds];
	_face.alpha = 0.0;
	[_screen addSubview:_face];
	CGFloat middle = 812.0 * 0.34;
	_faceDate = [self labelWithSize:19 weight:UIFontWeightRegular alpha:0.72 in:_face];
	_faceDate.frame = [self rectWithX:0 y:middle - 76 width:width height:24];
	_faceTime = [self labelWithSize:86 weight:UIFontWeightThin alpha:0.92 in:_face];
	_faceTime.frame = [self rectWithX:0 y:middle - 52 width:width height:102];
	_faceBattery = [self labelWithSize:16 weight:UIFontWeightRegular alpha:0.62 in:_face];
	_faceBattery.textAlignment = NSTextAlignmentLeft;
	_faceBattery.frame = [self rectWithX:width / 2.0 + 2 y:middle + 52 width:60 height:22];
	_faceBatteryIcon = [self icon:@"battery.75" size:17 alpha:0.62 in:_face];
	_faceBatteryIcon.frame = [self rectWithX:width / 2.0 - 34 y:middle + 52 width:32 height:22];
}

// Hoàng hôn trên biển, tự vẽ.
- (UIImage *)paintWallpaper:(CGSize)size {
	UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
	format.opaque = YES;
	format.scale = 3.0;
	format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
	return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *renderer) {
		CGContextRef context = renderer.CGContext;
		CGFloat w = size.width, h = size.height, horizon = h * 0.60;
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		NSArray *sky = @[(id)AODHex(0x123A6E).CGColor, (id)AODHex(0x2C77AE).CGColor, (id)AODHex(0xF2A76B).CGColor, (id)AODHex(0xFFD9A0).CGColor];
		CGFloat stops[] = { 0.0, 0.42, 0.88, 1.0 };
		CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)sky, stops);
		CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(0, horizon), kCGGradientDrawsAfterEndLocation);
		CGGradientRelease(gradient);
		[AODHex(0xFFF0CF) setFill];
		CGFloat sun = w * 0.17;
		[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(w * 0.66 - sun, horizon - sun * 1.15, sun * 2.0, sun * 2.0)] fill];
		const uint32_t colors[] = { 0x2F8FA8, 0x1D7391, 0x125877, 0x0B3F5C, 0x072C44 };
		for (NSInteger i = 0; i < 5; i++) {
			CGFloat top = horizon + (h - horizon) * (i == 0 ? 0.0 : 0.10 + 0.19 * (i - 0.4)), swell = i == 0 ? 0.0 : h * (0.006 + 0.0035 * i), phase = i * 1.9;
			UIBezierPath *wave = [UIBezierPath bezierPath];
			[wave moveToPoint:CGPointMake(0, h)];
			for (CGFloat x = 0; x <= w + 1.0; x += 1.0) [wave addLineToPoint:CGPointMake(x, top + swell * sin(x / w * M_PI * (3.2 - i * 0.35) + phase))];
			[wave addLineToPoint:CGPointMake(w + 1.0, h)];
			[wave closePath];
			[AODHex(colors[i]) setFill];
			[wave fill];
			if (i == 0) {  // vệt nắng trên mặt nước
				[[AODHex(0xFFE2B0) colorWithAlphaComponent:0.75] setFill];
				for (NSInteger j = 0; j < 4; j++) {
					CGFloat length = w * (0.26 - 0.045 * j);
					[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(w * 0.66 - length / 2.0 + (j % 2 ? 3.0 : -2.0), horizon + h * (0.010 + 0.013 * j), length, h * 0.0045) cornerRadius:h * 0.002] fill];
				}
			}
		}
		CGColorSpaceRelease(space);
	}];
}

// Cùng công thức với tweak: thanh trượt 0...100 thành độ nhòe 1,2...13 điểm trên máy thật.
- (void)renderBlur {
	if (fabsf(_renderedSoftness - _values.softness) < 0.5f && _soft.image) return;
	_renderedSoftness = _values.softness;
	CGFloat sigma = (1.2 + 11.8 * pow(_values.softness / 100.0, 1.5)) * _unit * _wallpaper.scale;
	CGImageRef source = _wallpaper.CGImage;
	size_t width = CGImageGetWidth(source), height = CGImageGetHeight(source);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(space);
	if (!context) return;
	CGContextDrawImage(context, CGRectMake(0, 0, width, height), source);
	vImage_Buffer picture = { CGBitmapContextGetData(context), height, width, CGBitmapContextGetBytesPerRow(context) }, spare = picture;
	spare.data = malloc(picture.rowBytes * height);
	if (spare.data) {
		uint32_t box = (uint32_t)floor(sigma * 3.0 * sqrt(2.0 * M_PI) / 4.0 + 0.5) | 1;  // ba lần trung bình cộng gần bằng một lần Gauss
		vImageBoxConvolve_ARGB8888(&picture, &spare, NULL, 0, 0, box, box, NULL, kvImageEdgeExtend);
		vImageBoxConvolve_ARGB8888(&spare, &picture, NULL, 0, 0, box, box, NULL, kvImageEdgeExtend);
		vImageBoxConvolve_ARGB8888(&picture, &spare, NULL, 0, 0, box, box, NULL, kvImageEdgeExtend);
		memcpy(picture.data, spare.data, picture.rowBytes * height);
		free(spare.data);
		CGImageRef image = CGBitmapContextCreateImage(context);
		_soft.image = [UIImage imageWithCGImage:image scale:_wallpaper.scale orientation:UIImageOrientationUp];
		CGImageRelease(image);
	}
	CGContextRelease(context);
}

- (void)write:(NSString *)text to:(UILabel *)label {
	if (![label.text isEqualToString:text]) label.text = text;
}

- (void)setNow:(NSDate *)now {
	_now = now;
	_faceFormatter.dateFormat = _values.timeFormat == 2 || (_values.timeFormat == 0 && [self phoneUses12Hour]) ? @"h:mm" : @"HH:mm";
	NSString *date = [_dateFormatter stringFromDate:now];
	[self write:[_lockFormatter stringFromDate:now] to:_time];
	[self write:[_faceFormatter stringFromDate:now] to:_faceTime];
	[self write:date to:_date];
	[self write:date to:_faceDate];
}

- (void)setBatteryLevel:(float)level {
	_batteryLevel = level;
	NSInteger percent = lroundf(level * 100.0f);
	NSString *text = [NSString stringWithFormat:@"%ld%%", (long)percent];
	NSString *name = percent > 87 ? @"battery.100" : percent > 62 ? @"battery.75" : percent > 37 ? @"battery.50" : percent > 10 ? @"battery.25" : @"battery.0";
	[self write:text to:_statusBattery];
	[self write:text to:_faceBattery];
	_statusIcon.image = _faceBatteryIcon.image = AODSymbol(name, 17.0 * _unit, UIImageSymbolWeightRegular);
	_statusIcon.tintColor = percent < 20 ? AODHex(0xFF6B5E) : [UIColor whiteColor];
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	_ring.strokeEnd = MAX(0.02, level);
	[CATransaction commit];
}

// Độ sáng chỉnh bằng phần trăm ánh sáng, còn mắt thấy theo đường cong: 12% ánh sáng trông như gần một nửa. Vẽ đúng như mắt thấy.
- (CGFloat)glow {
	BOOL stays = _values.style == 0 && (_values.blur || _values.circle);
	float light = stays ? MAX(_values.brightness, _values.wallpaperLight) : _values.brightness;
	return pow(light / 100.0, 1.0 / 2.8) * (_powerSaving ? 0.9 : 1.0);
}

// Cùng công thức với tweak: hình nền tối hơn đồng hồ một chút để chữ vẫn nổi.
- (CGFloat)paperShade {
	return 1.0 - pow(0.55 * MIN(1.0, _values.wallpaperLight / MAX(_values.wallpaperLight, _values.brightness)), 1.0 / 2.2);
}

// Cụm đồng hồ trong hình vẽ cao từ đâu tới đâu, để xếp hình tròn theo cùng công thức với tweak.
- (AODCircle)circle {
	BOOL widgets = AODHasWidgets();
	return AODPlanCircle(_screen.bounds.size, 44.0 * _unit, [self rectWithX:0 y:widgets ? 90 : 112 width:375 height:widgets ? 200 : 112], _values.clockAbove);
}

- (void)show:(AODScreen)screen duration:(NSTimeInterval)duration {
	BOOL showing = screen == AODScreenShowing, apple = _values.style == 0, stays = apple && _values.blur, round = showing && apple && _values.circle;
	if (!showing) _shift = CGPointZero;
	if (showing && (stays || round)) [self renderBlur];
	CGFloat zoom = showing && !UIAccessibilityIsReduceMotionEnabled() ? kZoom : 1.0, dim = screen == AODScreenAwake ? 0.0 : showing ? 1.0 - [self glow] : 1.0;
	CGAffineTransform move = CGAffineTransformMakeTranslation(_shift.x, _shift.y);
	CGAffineTransform paper = CGAffineTransformScale(stays ? move : CGAffineTransformIdentity, _values.sink ? zoom : 1.0, _values.sink ? zoom : 1.0);
	AODCircle circle = [self circle];
	void (^movePaper)(void) = ^{ self->_sharp.transform = self->_soft.transform = round ? AODPictureInCircle(circle, self->_screen.bounds.size) : paper; };
	void (^moveClock)(void) = ^{ self->_clock.transform = CGAffineTransformScale(round ? CGAffineTransformTranslate(move, 0.0, circle.clockMove) : move, zoom, zoom); };
	BOOL turning = screen != AODScreenOff && round != _round && duration > 0.0 && !UIAccessibilityIsReduceMotionEnabled();
	if (screen != AODScreenOff) {
		CGFloat covering = AODCircleCovering(circle.center, _screen.bounds.size);
		if (turning && round) AODSetCircleMask(_mask, circle.center, covering, 0.1, 0.0, nil);
		AODSetCircleMask(_mask, circle.center, round ? circle.radius : covering, round ? 0.03 : 0.1, turning ? round ? kCircleClose : kCircleOpen : 0.0, round ? AODCircleCloseCurve() : AODCircleOpenCurve());
		_round = round;
	}
	if (turning) {
		AODAnimateAlong(round ? AODCircleCloseCurve() : AODCircleOpenCurve(), round ? kCircleClose : kCircleOpen, movePaper, nil);
		AODAnimateAlong(round ? AODClockMoveCurve() : AODCircleOpenCurve(), round ? kCircleClose : kCircleOpen, moveClock, nil);
	}
	void (^changes)(void) = ^{
		self->_dim.alpha = dim;
		if (screen == AODScreenOff) return;  // tắt hẳn: chỉ phủ đen, bên dưới giữ nguyên
		if (!turning) {
			movePaper();
			moveClock();
		}
		self->_paper.transform = round ? move : CGAffineTransformIdentity;
		self->_soft.alpha = showing && (stays || round) ? 1.0 : 0.0;
		self->_shade.alpha = !showing || round ? 0.0 : stays ? [self paperShade] : 1.0;
		self->_cards.transform = CGAffineTransformScale(move, zoom, zoom);
		self->_face.transform = move;
		self->_clock.alpha = showing && !apple ? 0.0 : 1.0;
		self->_face.alpha = showing && !apple ? 1.0 : 0.0;
		self->_cards.alpha = !showing || (apple && self->_values.notifications) ? 1.0 : 0.0;
		self->_corners.alpha = showing ? 0.0 : 1.0;
		for (UIView *card in self->_cardViews) card.backgroundColor = showing && !stays ? [UIColor colorWithWhite:1.0 alpha:0.10] : [AODHex(0x1C4560) colorWithAlphaComponent:0.62];
	};
	if (duration <= 0.0) [UIView performWithoutAnimation:changes];
	else [UIView animateWithDuration:duration delay:0.0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:changes completion:nil];
}

// Khoảng dịch tính bằng pixel của máy thật, vẽ gấp đôi cho dễ thấy.
- (void)shiftBy:(CGPoint)pixels {
	CGFloat scale = [UIScreen mainScreen].scale;
	_shift = CGPointMake(pixels.x / scale * _unit * 2.0, pixels.y / scale * _unit * 2.0);
	[self show:AODScreenShowing duration:0.2];
}

- (void)pressSideButton {
	UIView *button = _sideButton;
	button.transform = CGAffineTransformMakeTranslation(-2.0, 0.0);
	[UIView animateWithDuration:0.25 delay:0.08 options:UIViewAnimationOptionAllowUserInteraction animations:^{ button.transform = CGAffineTransformIdentity; } completion:nil];
}

@end

#pragma mark - Đầu trang

static const CGFloat kTopPad = 12.0, kBottomPad = 30.0, kCompact = 190.0;
static const float kLowLevel = 0.15f, kUsualLevel = 0.8f;

@implementation AODPreviewHeader {
	AODPhoneView *_phone;
	UILabel *_title, *_detail, *_sceneTitle;
	UIButton *_power;
	NSArray<UIButton *> *_sceneButtons;
	CAShapeLayer *_front, *_back;
	UIImpactFeedbackGenerator *_haptic;
	NSTimer *_timer;
	AODValues _v;
	AODScreen _screen;
	AODScene _scene;
	NSString *_offReason, *_note;
	CFTimeInterval _since, _nextShift;
	BOOL _saving;
}

- (instancetype)initWithScreenHeight:(CGFloat)height {
	if (!(self = [super initWithFrame:CGRectZero])) return nil;
	_scene = AODSceneNone;
	_back = [CAShapeLayer layer];
	_front = [CAShapeLayer layer];
	[self.layer addSublayer:_back];
	[self.layer addSublayer:_front];
	_phone = [[AODPhoneView alloc] initWithHeight:round(MIN(304.0, MAX(210.0, height * 0.37)))];
	[self addSubview:_phone];
	[_phone addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(phoneTapped:)]];

	_title = [self labelWithFont:AODFont(17, UIFontWeightSemibold, 19) color:AODSeaText()];
	_detail = [self labelWithFont:AODFont(13, UIFontWeightRegular, 14) color:AODSeaSubtext()];
	_detail.numberOfLines = 4;
	_detail.adjustsFontSizeToFitWidth = YES;
	_detail.minimumScaleFactor = 0.8;
	_sceneTitle = [self labelWithFont:AODFont(12, UIFontWeightRegular, 13) color:AODSeaSubtext()];
	_sceneTitle.text = @"Thử khi máy";

	UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
	look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
	look.baseBackgroundColor = AODSeaStrong();
	look.baseForegroundColor = AODOnStrong();
	look.image = AODSymbol(@"power", 14, UIImageSymbolWeightSemibold);
	look.imagePadding = 7.0;
	look.contentInsets = NSDirectionalEdgeInsetsMake(0, 10, 0, 12);
	_power = [UIButton buttonWithConfiguration:look primaryAction:nil];
	[_power addTarget:self action:@selector(powerPressed) forControlEvents:UIControlEventTouchUpInside];
	[self addSubview:_power];

	NSMutableArray *buttons = [NSMutableArray array];
	for (NSInteger i = 0; i < 3; i++) {
		UIButtonConfiguration *tile = [UIButtonConfiguration filledButtonConfiguration];
		tile.image = AODSymbol(@[@"battery.25", @"moon.fill", @"eye.slash.fill"][i], 14, UIImageSymbolWeightMedium);
		tile.imagePlacement = NSDirectionalRectEdgeTop;
		tile.imagePadding = 3.0;
		tile.contentInsets = NSDirectionalEdgeInsetsZero;
		tile.attributedTitle = [[NSAttributedString alloc] initWithString:@[@"Pin 15%", @"Ban đêm", @"Bị che"][i] attributes:@{ NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightMedium] }];
		tile.titleLineBreakMode = NSLineBreakByClipping;
		tile.background.cornerRadius = 10.0;
		tile.cornerStyle = UIButtonConfigurationCornerStyleFixed;
		UIButton *button = [UIButton buttonWithConfiguration:tile primaryAction:nil];
		button.tag = i;
		button.configurationUpdateHandler = ^(UIButton *sender) {
			UIButtonConfiguration *current = sender.configuration;
			current.baseBackgroundColor = sender.selected ? AODSeaStrong() : AODSeaTile();
			current.baseForegroundColor = sender.selected ? AODOnStrong() : AODSeaText();
			sender.configuration = current;
		};
		[button addTarget:self action:@selector(sceneTapped:) forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:button];
		[buttons addObject:button];
	}
	_sceneButtons = buttons;
	_haptic = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
	[self paint];
	return self;
}

- (UILabel *)labelWithFont:(UIFont *)font color:(UIColor *)color {
	UILabel *label = [UILabel new];
	label.font = font;
	label.textColor = color;
	[self addSubview:label];
	return label;
}

#pragma mark Bố cục

- (CGFloat)compactHeight { return kTopPad + kCompact + kBottomPad; }
- (CGFloat)fullHeight { return kTopPad + MAX(kCompact, _phone.bounds.size.height) + kBottomPad; }

- (CGPathRef)newWaveAt:(CGFloat)level swell:(CGFloat)swell phase:(CGFloat)phase CF_RETURNS_RETAINED {
	CGFloat width = self.bounds.size.width;
	CGMutablePathRef path = CGPathCreateMutable();
	CGPathMoveToPoint(path, NULL, 0, 0);
	for (CGFloat x = 0; x <= width + 2.0; x += 2.0) CGPathAddLineToPoint(path, NULL, x, level + swell * sin(x / 210.0 * 2.0 * M_PI + phase));
	CGPathAddLineToPoint(path, NULL, width + 2.0, 0);
	CGPathCloseSubpath(path);
	return path;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGSize size = self.bounds.size;
	if (size.width < 1.0) return;
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	CGPathRef back = [self newWaveAt:size.height - 8.0 swell:5.0 phase:2.4], front = [self newWaveAt:size.height - 15.0 swell:5.0 phase:0.3];
	_back.path = back;
	_front.path = front;
	CGPathRelease(back);
	CGPathRelease(front);
	[CATransaction commit];

	CGFloat room = size.height - _topInset - kTopPad - kBottomPad, slot = _phone.bounds.size.width, gap = 22.0;
	CGFloat content = MIN(size.width - 40.0, 420.0), left = round((size.width - content) / 2.0), middle = _topInset + kTopPad + room / 2.0;
	CGFloat zoom = MIN(1.0, room / _phone.bounds.size.height);
	_phone.transform = CGAffineTransformMakeScale(zoom, zoom);
	_phone.center = CGPointMake(left + slot / 2.0, middle);

	CGFloat x = left + slot + gap, width = MIN(content - slot - gap, 230.0), y = round(middle - 186.0 / 2.0);
	_title.frame = CGRectMake(x, y, width, 22);
	CGFloat wanted = [_detail sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height;
	_detail.frame = CGRectMake(x, y + 24, width, MIN(50.0, ceil(wanted)));
	_power.frame = CGRectMake(x, y + 82, width, 36);
	_sceneTitle.frame = CGRectMake(x, y + 124, width, 16);
	CGFloat tile = floor((width - 12.0) / 3.0);
	for (UIButton *button in _sceneButtons) button.frame = CGRectMake(x + button.tag * (tile + 6.0), y + 142, tile, 44);
}

- (void)setTopInset:(CGFloat)inset {
	if (_topInset == inset) return;
	_topInset = inset;
	[self setNeedsLayout];
}

- (void)paint {
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	_front.fillColor = [AODSeaHigh() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
	_back.fillColor = [AODSeaMid() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
	[CATransaction commit];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
	[super traitCollectionDidChange:previous];
	[self paint];
}

// Nút nguồn vẽ bên sườn máy rất nhỏ: chạm gần đó cũng tính.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
	UIView *hit = [super hitTest:point withEvent:event];
	return hit == self && CGRectContainsPoint(CGRectInset(_phone.frame, -12.0, 0.0), point) ? _phone : hit;
}

#pragma mark Đọc cài đặt

- (float)number:(NSString *)key default:(float)standard {
	id value = _valueForKey ? _valueForKey(key) : nil;
	return [value respondsToSelector:@selector(floatValue)] ? [value floatValue] : standard;
}

- (void)readValues {
	_v.enabled = [self number:@"enabled" default:1] > 0;
	_v.style = [self number:@"style" default:0];
	_v.notifications = [self number:@"notifications" default:0] > 0;
	_v.circle = [self number:@"wallpaperCircle" default:0] > 0;
	_v.clockAbove = [self number:@"circleClock" default:0] > 0;
	_v.sink = !_v.circle && [self number:@"wallpaperSink" default:0] > 0;  // như tweak: có hình tròn thì hai mục này nghỉ
	_v.blur = !_v.circle && [self number:@"wallpaperBlur" default:0] > 0;
	_v.softness = MIN(100, MAX(0, [self number:@"wallpaperSoftness" default:25]));
	_v.wallpaperLight = MIN(70, MAX(10, [self number:@"wallpaperLight" default:35]));
	_v.timeFormat = [self number:@"timeFormat" default:0];
	_v.brightness = MIN(40, MAX(1, [self number:@"brightness" default:12]));
	_v.duration = [self number:@"duration" default:0];
	_v.lowBatteryOff = [self number:@"lowBatteryOff" default:1] > 0;
	_v.saver = [self number:@"saver" default:0] > 0;
	_v.nightOff = [self number:@"nightOff" default:0] > 0;
	_v.nightFrom = MIN(23, MAX(0, [self number:@"nightFrom" default:23]));
	_v.nightTo = MIN(23, MAX(0, [self number:@"nightTo" default:6]));
	_v.pixelShift = [self number:@"pixelShift" default:1] > 0;
	_v.shiftInterval = [self number:@"shiftInterval" default:60];
	_v.shiftRange = MIN(40, MAX(2, [self number:@"shiftRange" default:12]));
	_v.pocketMode = [self number:@"pocketMode" default:1] > 0;
	_phone.values = _v;
}

- (void)reload {
	AODValues before = _v;
	[self readValues];
	_phone.now = [self simulatedDate];
	_phone.batteryLevel = _scene == AODSceneBattery ? kLowLevel : kUsualLevel;
	if (_screen != AODScreenAwake && before.enabled != _v.enabled) [self relock];
	else [_phone show:_screen duration:0.0];
	[self describe];
}

- (void)settingChanged:(NSString *)key {
	[self readValues];
	_scene = [key isEqualToString:@"lowBatteryOff"] ? AODSceneBattery : [key hasPrefix:@"night"] ? AODSceneNight : [key isEqualToString:@"pocketMode"] ? AODSceneCovered : AODSceneNone;
	_note = [self noteFor:key];
	if (_screen == AODScreenAwake) [_phone pressSideButton];
	BOOL circle = _v.circle && _v.style == 0 && ([key isEqualToString:@"wallpaperCircle"] || [key isEqualToString:@"circleClock"]);
	if ((circle || ([key isEqualToString:@"wallpaperSink"] && _v.sink)) && _screen == AODScreenShowing) {  // chỉ thấy được lúc khóa và mở máy
		NSString *note = _note;
		[self wake];
		_note = note;
		[self performSelector:@selector(relock) withObject:nil afterDelay:circle ? 0.9 : 0.75];
		return;
	}
	[self relock];
	if (_screen == AODScreenShowing && [key isEqualToString:@"pixelShift"] && _v.pixelShift) _nextShift = 0.5;
}

- (void)dragValue:(float)value forKey:(NSString *)key {
	BOOL range = [key isEqualToString:@"shiftRange"];
	if ([key isEqualToString:@"brightness"]) _v.brightness = value;
	else if ([key isEqualToString:@"wallpaperLight"]) _v.wallpaperLight = value;
	else if ([key isEqualToString:@"wallpaperSoftness"]) _v.softness = value;
	else if (range) _v.shiftRange = value;
	else return;
	_phone.values = _v;
	_note = [self noteFor:key];
	BOOL fresh = _screen != AODScreenShowing || _scene != AODSceneNone;
	_scene = AODSceneNone;
	if (fresh) {
		[self relock];
	} else {
		_since = CACurrentMediaTime();
		if (range && _v.pixelShift) [_phone shiftBy:CGPointMake(value, value)];
		else [_phone show:AODScreenShowing duration:0.12];
		_nextShift = 0.8;
		[self describe];
	}
}

// Mục vừa đổi không làm màn hình khác đi thì nói vì sao, kẻo tưởng mô phỏng bị hỏng.
- (NSString *)noteFor:(NSString *)key {
	BOOL minimal = _v.style == 1, light = [key isEqualToString:@"wallpaperLight"], softness = [key isEqualToString:@"wallpaperSoftness"];
	if (minimal && ([key hasPrefix:@"wallpaper"] || [key hasPrefix:@"circle"] || [key isEqualToString:@"notifications"])) return @"Mục này chỉ dùng cho kiểu Giống Apple.";
	if (!minimal && [key isEqualToString:@"timeFormat"]) return @"Mục này chỉ dùng cho kiểu Tối giản.";
	if ([key isEqualToString:@"wallpaperCircle"] && _v.circle) return _v.clockAbove ? @"Hình nền thu vào hình tròn, đồng hồ trượt nhẹ lên trên." : @"Hình nền thu vào hình tròn, đồng hồ trượt nhẹ xuống dưới.";
	if ([key isEqualToString:@"circleClock"]) return !_v.circle ? @"Bật “Thu hình nền vào hình tròn” thì mục này mới có tác dụng." : _v.clockAbove ? @"Đồng hồ trượt lên trên hình tròn." : @"Đồng hồ trượt xuống dưới hình tròn.";
	if (_v.circle && ([key isEqualToString:@"wallpaperSink"] || [key isEqualToString:@"wallpaperBlur"])) return @"Đang thu vào hình tròn nên mục này tạm nghỉ.";
	if ((light || softness) && !_v.blur && !_v.circle) return @"Bật “Làm mờ hình nền” hoặc hình tròn thì mục này mới có tác dụng.";
	if ([key isEqualToString:@"brightness"] && !minimal && (_v.blur || _v.circle) && _v.wallpaperLight >= _v.brightness)
		return [NSString stringWithFormat:@"Hình nền đang ở lại nên AOD dùng mức sáng hình nền %.0f%%.", _v.wallpaperLight];
	if ([key isEqualToString:@"wallpaperSink"] && _v.sink) return @"Hình nền lùi nhẹ cùng đồng hồ lúc tắt và bật máy.";
	if ([key hasPrefix:@"shift"] && !_v.pixelShift) return @"Bật “Dịch chuyển pixel” thì mục này mới có tác dụng.";
	if (([key hasPrefix:@"shift"] || [key isEqualToString:@"pixelShift"]) && _v.pixelShift) return @"Đồng hồ dịch nhẹ để không lưu ảnh, ở đây tua nhanh.";
	if ([key isEqualToString:@"saver"] && _v.saver) return @"Sau 1 phút thì Nguồn điện thấp tự bật, ở đây tua nhanh.";
	return nil;
}

#pragma mark Khóa và mở

- (BOOL)isNight:(NSInteger)hour {
	if (!_v.nightOff || _v.nightFrom == _v.nightTo) return NO;
	return _v.nightFrom < _v.nightTo ? hour >= _v.nightFrom && hour < _v.nightTo : hour >= _v.nightFrom || hour < _v.nightTo;
}

// Giờ thật của máy. Chọn "Ban đêm" thì nhảy vào khung giờ nghỉ, không chọn mà giờ thật lại nằm trong khung đó thì lấy giữa buổi
// còn lại, để lúc nào cũng thử được cả hai.
- (NSDate *)simulatedDate {
	NSDate *now = [NSDate date];
	NSCalendar *calendar = [NSCalendar currentCalendar];
	NSInteger hour = [calendar component:NSCalendarUnitHour fromDate:now];
	if (_scene == AODSceneNight) return [calendar dateBySettingHour:_v.nightFrom minute:30 second:0 ofDate:now options:0] ?: now;
	if (![self isNight:hour]) return now;
	return [calendar dateBySettingHour:(_v.nightTo + (_v.nightFrom - _v.nightTo + 24) % 24 / 2) % 24 minute:9 second:0 ofDate:now options:0] ?: now;
}

- (NSString *)reasonToStayOff {
	if (!_v.enabled) return @"AOD đang tắt nên màn hình đen hẳn.";
	if (_scene == AODSceneBattery && _v.lowBatteryOff) return @"Pin 15%, dưới 20% nên AOD không hiện.";
	if (_scene == AODSceneNight && [self isNight:_v.nightFrom])
		return [NSString stringWithFormat:@"Đang giờ tắt ban đêm, từ %ld giờ đến %ld giờ.", (long)_v.nightFrom, (long)_v.nightTo];
	return nil;
}

- (void)relock {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(relock) object:nil];
	AODScreen before = _screen;
	_saving = _phone.powerSaving = NO;
	_phone.now = [self simulatedDate];
	_phone.batteryLevel = _scene == AODSceneBattery ? kLowLevel : kUsualLevel;
	_offReason = [self reasonToStayOff];
	_since = CACurrentMediaTime();
	_nextShift = [self shiftStep];
	_screen = _offReason ? AODScreenOff : AODScreenShowing;
	[_phone show:_screen duration:before == AODScreenAwake ? 0.5 : 0.3];
	[self describe];
}

- (void)wake {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(relock) object:nil];
	_screen = AODScreenAwake;
	_note = nil;
	_saving = _phone.powerSaving = NO;
	[_phone show:_screen duration:_v.sink ? 0.45 : 0.35];
	[self describe];
}

- (void)turnOffBecause:(NSString *)reason {
	_screen = AODScreenOff;
	_offReason = reason;
	[_phone show:_screen duration:0.3];
	[self describe];
}

- (void)powerPressed {
	[_haptic impactOccurred];
	[_phone pressSideButton];
	_note = nil;
	if (_screen == AODScreenAwake) [self relock];
	else [self wake];
}

// Chạm màn hình khi đang tắt thì về màn hình khóa, như máy thật. Chạm mép phải là bấm nút nguồn.
- (void)phoneTapped:(UITapGestureRecognizer *)tap {
	CGPoint point = [tap locationInView:_phone];
	if (point.x > _phone.bounds.size.width * 0.86) [self powerPressed];
	else if (_screen != AODScreenAwake) [self wake];
}

- (void)sceneTapped:(UIButton *)button {
	BOOL off = _scene == button.tag;
	_scene = off ? AODSceneNone : button.tag;
	_note = nil;
	if (off && _screen == AODScreenAwake) {
		[self reload];
		return;
	}
	if (_screen == AODScreenAwake) [_phone pressSideButton];
	[self relock];
}

#pragma mark Thời gian, tua nhanh

- (CFTimeInterval)shiftStep {
	return _v.shiftInterval <= 30 ? 1.2 : _v.shiftInterval <= 60 ? 2.0 : _v.shiftInterval <= 120 ? 3.0 : 4.5;
}

- (CFTimeInterval)durationStep {
	return _v.duration <= 15 ? 5.0 : _v.duration <= 30 ? 6.0 : _v.duration <= 60 ? 7.0 : 9.0;
}

- (void)start {
	if (_timer) return;
	__weak AODPreviewHeader *weakSelf = self;
	_timer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
	[[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)stop {
	[_timer invalidate];
	_timer = nil;
}

- (void)tick {
	_phone.now = [self simulatedDate];
	if (_screen != AODScreenShowing) return;
	CFTimeInterval elapsed = CACurrentMediaTime() - _since;
	if (_scene == AODSceneCovered && _v.pocketMode && elapsed > 0.9) {
		[self turnOffBecause:@"Máy đang bị che nên tắt hẳn. Bỏ che ra thì AOD hiện lại."];
		return;
	}
	if (_v.duration > 0 && elapsed >= [self durationStep]) {
		NSString *length = _v.duration < 60 ? [NSString stringWithFormat:@"%ld giây", (long)_v.duration] : [NSString stringWithFormat:@"%ld phút", (long)_v.duration / 60];
		[self turnOffBecause:[NSString stringWithFormat:@"Đã hết %@ nên màn hình tắt hẳn.", length]];
		return;
	}
	if (_v.saver && !_saving && elapsed > 2.5) {
		_saving = _phone.powerSaving = YES;
		_note = nil;
		[_phone show:AODScreenShowing duration:0.5];
	}
	if (_v.pixelShift && elapsed >= _nextShift) {
		_nextShift = elapsed + [self shiftStep];
		NSInteger range = MAX(1, lroundf(_v.shiftRange));
		[_phone shiftBy:CGPointMake((NSInteger)arc4random_uniform((uint32_t)(2 * range + 1)) - range, (NSInteger)arc4random_uniform((uint32_t)(2 * range + 1)) - range)];
	}
	[self describe];
}

#pragma mark Lời giải thích

- (NSString *)showingText {
	NSMutableArray<NSString *> *parts = [NSMutableArray array];
	BOOL stays = _v.style == 0 && _v.blur;
	if (_scene == AODSceneBattery) [parts addObject:@"Pin 15% mà AOD vẫn hiện vì mục “Tự tắt khi pin dưới 20%” đang tắt."];
	else if (_scene == AODSceneNight) [parts addObject:_v.nightOff ? @"Hai mốc giờ giống nhau nên mục này không có tác dụng." : @"Ban đêm mà AOD vẫn hiện vì mục “Tắt AOD ban đêm” đang tắt."];
	else if (_scene == AODSceneCovered) [parts addObject:_v.pocketMode ? @"Máy sắp bị che." : @"Máy bị che mà AOD vẫn hiện vì mục “Tắt khi bị che” đang tắt."];
	else if (_note) [parts addObject:_note];
	else if (_v.style == 1) [parts addObject:[NSString stringWithFormat:@"Đồng hồ tối giản, sáng %.0f%%.", _v.brightness]];
	else if (_v.circle) [parts addObject:[NSString stringWithFormat:@"Hình nền thu trong hình tròn, sáng %.0f%%.", MAX(_v.brightness, _v.wallpaperLight)]];
	else if (stays) [parts addObject:[NSString stringWithFormat:@"Hình nền mờ ở lại, sáng %.0f%%.", MAX(_v.brightness, _v.wallpaperLight)]];
	else [parts addObject:[NSString stringWithFormat:@"Giữ %@, sáng %.0f%%.", _v.notifications ? AODHasWidgets() ? @"đồng hồ, widget, nhạc và thông báo" : @"đồng hồ, nhạc và thông báo" : AODHasWidgets() ? @"đồng hồ và widget" : @"đồng hồ và ngày", _v.brightness]];
	if (_v.duration > 0) {
		NSInteger left = MAX(0, lround(_v.duration * (1.0 - (CACurrentMediaTime() - _since) / [self durationStep])));
		[parts addObject:left < 60 ? [NSString stringWithFormat:@"Tắt sau %ld giây.", (long)left] : [NSString stringWithFormat:@"Tắt sau %ld:%02ld.", (long)left / 60, (long)left % 60]];
	}
	if (_saving) [parts addObject:@"Nguồn điện thấp đã bật."];
	return [parts componentsJoinedByString:@" "];
}

- (void)describe {
	BOOL awake = _screen == AODScreenAwake;
	NSString *title = awake ? @"Màn hình khóa" : _screen == AODScreenShowing ? @"Đang hiện AOD" : @"Màn hình tắt";
	NSString *detail = !awake ? (_screen == AODScreenShowing ? [self showingText] : _offReason)
		: _v.enabled ? @"Bấm nút nguồn để xem AOD với cài đặt hiện tại." : @"AOD đang tắt: bấm nút nguồn thì màn hình đen hẳn.";
	if (![_title.text isEqualToString:title]) {
		_title.text = title;
		UIButtonConfiguration *look = _power.configuration;
		look.attributedTitle = [[NSAttributedString alloc] initWithString:awake ? @"Tắt máy" : @"Bật máy" attributes:@{ NSFontAttributeName: AODFont(15, UIFontWeightSemibold, 17) }];
		_power.configuration = look;
		_phone.accessibilityLabel = [@"Máy mô phỏng. " stringByAppendingString:title];
	}
	if (![_detail.text isEqualToString:detail]) {
		_detail.text = detail;
		[self setNeedsLayout];
	}
	for (UIButton *button in _sceneButtons) {
		BOOL selected = button.tag == _scene;
		if (button.selected != selected) button.selected = selected;
	}
}

@end
