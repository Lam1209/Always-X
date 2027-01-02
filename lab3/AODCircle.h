// Hình nền thu vào hình tròn lúc tắt máy. Dùng chung cho tweak và cho máy mô phỏng trong Cài đặt, nên mọi khoảng cách đều
// tính theo bề ngang màn hình.
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

static const CFTimeInterval kCircleClose = 0.7;   // tắt máy: hình nền thu lại
static const CFTimeInterval kCircleOpen = 0.6;    // mở máy: hình tròn bung ra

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

// Cỡ và chỗ của ảnh khi hình tròn có bán kính radius. Hình tròn còn rộng hơn ảnh thì ảnh đứng yên. Khi nó đã nằm gọn trong
// ảnh thì ảnh mới nhỏ lại theo, quanh vùng giữa là chỗ thường có chủ thể, và vùng đó về đúng tâm. Ảnh nhỏ lại sớm hơn là lộ
// hai mép đen ở hai bên.
static inline CGAffineTransform AODPictureAtRadius(AODCircle circle, CGSize screen, CGFloat radius) {
	CGFloat wide = 0.42 * screen.width, left = MIN(1.0, MAX(0.0, (radius - circle.radius) / MAX(1.0, wide - circle.radius)));
	CGFloat small = circle.radius / wide, scale = small + (1.0 - small) * left;
	CGFloat x = circle.center.x - screen.width / 2.0, y = circle.center.y - screen.height / 2.0 + 0.05 * screen.height * small;
	return CGAffineTransformScale(CGAffineTransformMakeTranslation(x * (1.0 - left), y * (1.0 - left)), scale, scale);
}

// Bán kính đủ phủ kín màn hình khi tâm nằm ở center.
static inline CGFloat AODCircleCovering(CGPoint center, CGSize screen) {
	return hypot(MAX(center.x, screen.width - center.x), MAX(center.y, screen.height - center.y)) * 1.13;
}

static inline CAGradientLayer *AODNewCircleMask(CGRect bounds) {
	CAGradientLayer *mask = [CAGradientLayer layer];
	mask.type = kCAGradientLayerRadial;
	mask.colors = @[(id)[UIColor blackColor].CGColor, (id)[UIColor blackColor].CGColor, (id)[UIColor clearColor].CGColor, (id)[UIColor clearColor].CGColor];
	mask.frame = bounds;
	return mask;
}

// Dải màu kéo dài quá viền hình tròn chừng này rồi mới hết. Nếu hết đúng ở viền thì phần bên ngoài không trong suốt hẳn mà còn
// sót vài phần trăm của màu trước, trên màn hình OLED sẽ thấy cả khung ảnh lờ mờ quanh hình tròn.
static const CGFloat kCircleMaskReach = 1.25;

// Viền mềm khi hình tròn còn lớn, sắc dần khi nó nhỏ lại. soft: phần viền mờ, tính theo bán kính.
static inline void AODSetCircleMask(CAGradientLayer *mask, CGPoint center, CGFloat radius, CGFloat soft, CFTimeInterval duration, CAMediaTimingFunction *curve) {
	CGSize size = mask.bounds.size;
	NSDictionary<NSString *, id> *values = @{
		@"startPoint": [NSValue valueWithCGPoint:CGPointMake(center.x / size.width, center.y / size.height)],
		@"endPoint": [NSValue valueWithCGPoint:CGPointMake((center.x + radius * kCircleMaskReach) / size.width, (center.y + radius * kCircleMaskReach) / size.height)],
		@"locations": @[@0, @((1.0 - soft) / kCircleMaskReach), @(1.0 / kCircleMaskReach), @1]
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

// Thu lại: nhanh lúc đầu rồi êm dần. Bung ra: lấy đà một chút rồi chậm dần ở cuối. Đồng hồ: khởi đầu từ tốn, dừng thật êm.
static inline CAMediaTimingFunction *AODCircleCloseCurve(void) { return [CAMediaTimingFunction functionWithControlPoints:0.22 :0.5 :0.16 :1.0]; }
static inline CAMediaTimingFunction *AODCircleOpenCurve(void)  { return [CAMediaTimingFunction functionWithControlPoints:0.36 :0.1 :0.32 :1.0]; }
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

// Giá trị của nhịp tại thời điểm x (cả hai từ 0 tới 1).
static inline CGFloat AODCurveAt(CAMediaTimingFunction *curve, CGFloat x) {
	float first[2], second[2];
	[curve getControlPointAtIndex:1 values:first];
	[curve getControlPointAtIndex:2 values:second];
	CGFloat low = 0.0, high = 1.0, t = x;
	for (int i = 0; i < 24; i++) {
		t = (low + high) / 2.0;
		CGFloat u = 1.0 - t, at = 3.0 * u * u * t * first[0] + 3.0 * u * t * t * second[0] + t * t * t;
		if (at < x) low = t; else high = t;
	}
	CGFloat u = 1.0 - t;
	return 3.0 * u * u * t * first[1] + 3.0 * u * t * t * second[1] + t * t * t;
}

// Khép lại hoặc bung ra: viền tròn và ảnh bên trong đi cùng nhau, ở mỗi thời điểm ảnh luôn phủ kín hình tròn. Đang chạy dở mà
// đổi chiều thì đi tiếp từ chỗ đang có.
static inline void AODRunCircle(CAGradientLayer *mask, NSArray<UIView *> *pictures, AODCircle circle, CGSize screen, BOOL closing, CGFloat edge, CFTimeInterval duration) {
	CAMediaTimingFunction *curve = closing ? AODCircleCloseCurve() : AODCircleOpenCurve();
	CGFloat covering = AODCircleCovering(circle.center, screen), target = closing ? circle.radius : covering, from = covering;
	CAGradientLayer *shown = (CAGradientLayer *)(mask.animationKeys.count ? mask.presentationLayer ?: mask : mask);
	BOOL whole = shown.endPoint.x - shown.startPoint.x > 1.0;
	if (!whole || mask.animationKeys.count) from = (shown.endPoint.x - shown.startPoint.x) * mask.bounds.size.width / kCircleMaskReach;
	else AODSetCircleMask(mask, circle.center, covering, 0.1, 0.0, nil);  // đang phủ kín: bắt đầu khép từ quanh chính tâm mới
	AODSetCircleMask(mask, circle.center, target, closing ? edge : 0.1, duration, curve);

	NSMutableArray<NSValue *> *steps = [NSMutableArray array];
	for (int i = 0; i <= 40 && duration > 0.0; i++) {
		CGFloat radius = from + (target - from) * AODCurveAt(curve, i / 40.0);
		[steps addObject:[NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(AODPictureAtRadius(circle, screen, radius))]];
	}
	for (UIView *picture in pictures) {
		[picture.layer removeAnimationForKey:@"aodx.picture"];
		[UIView performWithoutAnimation:^{ picture.transform = AODPictureAtRadius(circle, screen, target); }];
		if (!steps.count) continue;
		CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
		animation.values = steps;
		animation.duration = duration;
		[picture.layer addAnimation:animation forKey:@"aodx.picture"];
	}
}
