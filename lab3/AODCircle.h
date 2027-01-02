// Hình nền thu vào hình tròn lúc tắt máy. Dùng chung cho tweak và cho máy mô phỏng trong Cài đặt, nên mọi khoảng cách đều
// tính theo bề ngang màn hình.
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

static const CFTimeInterval kCircleClose = 0.7;   // tắt máy: hình nền thu lại
static const CFTimeInterval kCircleOpen = 0.55;   // mở máy: hình tròn bung ra

typedef struct {
	CGPoint center;
	CGFloat radius;
	CGFloat clockMove;  // đồng hồ dịch xuống (dương) hoặc lên (âm) chừng này để không đè lên hình tròn
} AODCircle;

// cluster: khung của cụm đồng hồ, ngày và hàng widget ở chỗ bình thường. top: phần bị tai thỏ hoặc thanh trạng thái chiếm.
static inline AODCircle AODPlanCircle(CGSize screen, CGFloat top, CGRect cluster, BOOL clockAbove) {
	CGFloat unit = screen.width / 375.0;
	AODCircle circle = { { screen.width / 2.0, 0.0 }, 79.0 * unit, 0.0 };
	if (clockAbove) {
		circle.clockMove = -MIN(24.0 * unit, MAX(0.0, CGRectGetMinY(cluster) - top - 6.0 * unit));
		circle.center.y = MIN(CGRectGetMaxY(cluster) + circle.clockMove + 20.0 * unit + circle.radius, screen.height * 0.8 - circle.radius);
	} else {
		circle.center.y = top + 18.0 * unit + circle.radius;
		circle.clockMove = MAX(0.0, circle.center.y + circle.radius + 14.0 * unit - CGRectGetMinY(cluster));
	}
	return circle;
}

// Ảnh nhỏ lại quanh vùng giữa, chỗ thường có chủ thể, và vùng đó về đúng tâm hình tròn.
static inline CGAffineTransform AODPictureInCircle(AODCircle circle, CGSize screen) {
	CGFloat scale = 2.0 * circle.radius / (0.84 * screen.width);
	return CGAffineTransformScale(CGAffineTransformMakeTranslation(circle.center.x - screen.width / 2.0, circle.center.y - screen.height / 2.0 + 0.05 * screen.height * scale), scale, scale);
}

// Bán kính đủ phủ kín màn hình khi tâm nằm ở center.
static inline CGFloat AODCircleCovering(CGPoint center, CGSize screen) {
	return hypot(MAX(center.x, screen.width - center.x), MAX(center.y, screen.height - center.y)) * 1.13;
}

static inline CAGradientLayer *AODNewCircleMask(CGRect bounds) {
	CAGradientLayer *mask = [CAGradientLayer layer];
	mask.type = kCAGradientLayerRadial;
	mask.colors = @[(id)[UIColor blackColor].CGColor, (id)[UIColor blackColor].CGColor, (id)[UIColor clearColor].CGColor];
	mask.frame = bounds;
	return mask;
}

// Viền mềm khi hình tròn còn lớn, sắc dần khi nó nhỏ lại. soft: phần viền mờ, tính theo bán kính.
static inline void AODSetCircleMask(CAGradientLayer *mask, CGPoint center, CGFloat radius, CGFloat soft, CFTimeInterval duration, CAMediaTimingFunction *curve) {
	CGSize size = mask.bounds.size;
	NSDictionary<NSString *, id> *values = @{
		@"startPoint": [NSValue valueWithCGPoint:CGPointMake(center.x / size.width, center.y / size.height)],
		@"endPoint": [NSValue valueWithCGPoint:CGPointMake((center.x + radius) / size.width, (center.y + radius) / size.height)],
		@"locations": @[@0, @(1.0 - soft), @1]
	};
	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	for (NSString *key in values) {
		id from = [(mask.animationKeys.count ? mask.presentationLayer ?: mask : mask) valueForKey:key];
		[mask setValue:values[key] forKey:key];
		[mask removeAnimationForKey:key];
		if (duration <= 0.0) continue;
		CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:key];
		animation.fromValue = from;
		animation.toValue = values[key];
		animation.duration = duration;
		animation.timingFunction = curve;
		[mask addAnimation:animation forKey:key];
	}
	[CATransaction commit];
}

// Thu lại: nhanh lúc đầu rồi êm dần. Bung ra: đều tay hơn, chậm dần ở cuối. Đồng hồ: khởi đầu từ tốn, dừng thật êm.
static inline CAMediaTimingFunction *AODCircleCloseCurve(void) { return [CAMediaTimingFunction functionWithControlPoints:0.22 :0.5 :0.16 :1.0]; }
static inline CAMediaTimingFunction *AODCircleOpenCurve(void)  { return [CAMediaTimingFunction functionWithControlPoints:0.25 :0.4 :0.4 :1.0]; }
static inline CAMediaTimingFunction *AODClockMoveCurve(void)   { return [CAMediaTimingFunction functionWithControlPoints:0.36 :0.0 :0.14 :1.0]; }

// Animation của UIView theo đúng một trong các nhịp trên.
static inline void AODAnimateAlong(CAMediaTimingFunction *curve, CFTimeInterval duration, void (^changes)(void), void (^completion)(void)) {
	float first[2], second[2];
	[curve getControlPointAtIndex:1 values:first];
	[curve getControlPointAtIndex:2 values:second];
	UIViewPropertyAnimator *animator = [[UIViewPropertyAnimator alloc] initWithDuration:duration controlPoint1:CGPointMake(first[0], first[1]) controlPoint2:CGPointMake(second[0], second[1]) animations:changes];
	if (completion) [animator addCompletion:^(UIViewAnimatingPosition position) { completion(); }];
	[animator startAnimation];
}
