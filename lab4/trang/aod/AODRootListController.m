#import "AODRootListController.h"
#import "AODPreview.h"
#import <FrontBoardServices/FBSSystemService.h>
#import <Preferences/PSControlTableCell.h>
#import <Preferences/PSListItemsController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>
#import <SpringBoardServices/SBSRelaunchAction.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <spawn.h>
#define jbroot(x) (x)

extern char **environ;

static CFStringRef const kDomain = CFSTR("com.aodx.tweak");

// Hàng "AOD gần nhất": nội dung dài hơn một hàng thường nên nằm ở dòng thứ hai, dưới tên hàng.
@interface AODLastSessionCell : PSTableCell
@end

@implementation AODLastSessionCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier specifier:(PSSpecifier *)specifier {
	return [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuseIdentifier specifier:specifier];
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
	[super refreshCellContentsWithSpecifier:specifier];
	UILabel *value = self.detailTextLabel;
	value.text = [specifier performGetter];
	value.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
	value.textColor = AODSeaSubtext();
	value.adjustsFontSizeToFitWidth = YES;  // màn hình hẹp thì chữ nhỏ lại chứ không bị cắt
	value.minimumScaleFactor = 0.7;
}

@end

#pragma mark - Màu xanh biển cho cả trang

static void AODPaintPage(PSListController *page, UIColor *top) {
	page.table.backgroundColor = AODSeaPage();
	page.table.tintColor = AODSeaAccent();
	UINavigationBarAppearance *bar = [UINavigationBarAppearance new];
	[bar configureWithOpaqueBackground];
	bar.backgroundColor = top;
	bar.shadowColor = nil;
	page.navigationItem.standardAppearance = page.navigationItem.compactAppearance = page.navigationItem.scrollEdgeAppearance = bar;
}

static void AODPaintCell(UITableViewCell *cell) {
	cell.backgroundColor = AODSeaCell();
}

// Số cạnh thanh trượt có phần lẻ nên dài hơn chỗ dành cho nó: cho chữ nhỏ lại thay vì bị cắt mất nửa số.
static void AODFitNumbers(UIView *view) {
	if ([view isKindOfClass:[UILabel class]]) {
		((UILabel *)view).adjustsFontSizeToFitWidth = YES;
		((UILabel *)view).minimumScaleFactor = 0.6;
	}
	for (UIView *subview in view.subviews) AODFitNumbers(subview);
}

static void AODPaintGroupText(UIView *view) {
	if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) ((UITableViewHeaderFooterView *)view).textLabel.textColor = AODSeaSubtext();
}

// Trang con để chọn thời lượng, giờ, khoảng dịch: cùng màu với trang chính.
@interface AODListItemsController : PSListItemsController
@end

@implementation AODListItemsController

- (void)viewDidLoad {
	[super viewDidLoad];
	AODPaintPage(self, AODSeaPage());
}

- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
	if ([PSListItemsController instancesRespondToSelector:_cmd]) [super tableView:table willDisplayCell:cell forRowAtIndexPath:path];
	AODPaintCell(cell);
}

@end

#pragma mark - Trang chính

@implementation AODRootListController {
	int _reportToken;
	BOOL _listening, _waitingForReport;
	AODPreviewHeader *_preview;
	NSMapTable<UISlider *, PSSpecifier *> *_sliders;
}

- (NSMutableArray *)specifiers {
	if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
	return _specifiers;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	AODPaintPage(self, AODSeaHigh());
	_preview = [[AODPreviewHeader alloc] initWithScreenHeight:[UIScreen mainScreen].bounds.size.height];
	__weak AODRootListController *weakSelf = self;
	_preview.valueForKey = ^id(NSString *key) { return [weakSelf valueForKeyInSettings:key]; };
	[_preview reload];
	[self.table addSubview:_preview];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshLastSession) name:UIApplicationDidBecomeActiveNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshSwitch) name:UIApplicationDidBecomeActiveNotification object:nil];
}

// Nút trong Trung tâm điều khiển đổi cùng công tắc này, và trang này có thể đang mở ở phía dưới.
- (void)refreshSwitch {
	CFPreferencesAppSynchronize(kDomain);
	PSSpecifier *row = [self specifierForID:@"enabled"];
	if (row) [self reloadSpecifier:row];
	[_preview reload];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self refreshLastSession];
	[_preview start];
}

- (void)viewDidDisappear:(BOOL)animated {
	[super viewDidDisappear:animated];
	[_preview stop];
}

#pragma mark Máy mô phỏng ở đầu trang

- (id)valueForKeyInSettings:(NSString *)key {
	for (PSSpecifier *specifier in self.specifiers) {
		if ([[specifier propertyForKey:@"key"] isEqual:key]) return [self readPreferenceValue:specifier];
	}
	return nil;
}

// Mô phỏng nằm trong bảng nhưng luôn đứng yên ở mép trên: cuộn xuống thì nó thu nhỏ lại, chỉnh mục nào ở dưới cũng vẫn thấy.
// Màn hình xoay ngang thì quá thấp, để nó cuộn đi cùng danh sách.
- (void)placePreview {
	UITableView *table = self.table;
	CGFloat width = table.bounds.size.width, inset = table.adjustedContentInset.top, visible = table.bounds.size.height - inset - table.adjustedContentInset.bottom;
	if (!_preview || width < 1.0) return;
	BOOL pinned = visible > _preview.compactHeight + 200.0;
	CGFloat full = pinned ? _preview.fullHeight : _preview.compactHeight, top = table.contentOffset.y + inset;
	if (fabs(table.tableHeaderView.bounds.size.height - full) > 0.5 || fabs(table.tableHeaderView.bounds.size.width - width) > 0.5) {
		table.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, full)];
	}
	CGFloat height = pinned ? MAX(_preview.compactHeight, full - MAX(0.0, top)) : full;
	_preview.topInset = inset;
	_preview.frame = CGRectMake(0, pinned || top < 0.0 ? table.contentOffset.y : -inset, width, inset + height);
	_preview.layer.zPosition = 50.0;
	if (table.subviews.lastObject != _preview) [table bringSubviewToFront:_preview];
	table.verticalScrollIndicatorInsets = UIEdgeInsetsMake(pinned ? height : 0.0, 0, 0, 0);
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	[self placePreview];
}

// Đổi sáng/tối lúc trang đang mở: iOS đặt lại màu của từng hàng, nên tô lại.
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
	[super traitCollectionDidChange:previous];
	if (previous.userInterfaceStyle == self.traitCollection.userInterfaceStyle) return;
	dispatch_async(dispatch_get_main_queue(), ^{
		for (UITableViewCell *cell in self.table.visibleCells) AODPaintCell(cell);
	});
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	if ([PSListController instancesRespondToSelector:_cmd]) [super scrollViewDidScroll:scrollView];
	if (scrollView == self.table) [self placePreview];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
	UITableViewCell *cell = [super tableView:table cellForRowAtIndexPath:path];
	UIControl *control = [cell respondsToSelector:@selector(control)] ? ((PSControlTableCell *)cell).control : nil;
	if ([control isKindOfClass:[UISwitch class]]) ((UISwitch *)control).onTintColor = AODSeaAccent();
	if (![control isKindOfClass:[UISlider class]]) return cell;
	UISlider *slider = (UISlider *)control;
	if (!_sliders) _sliders = [NSMapTable weakToStrongObjectsMapTable];
	[_sliders setObject:[self specifierAtIndexPath:path] forKey:slider];
	slider.continuous = YES;
	[slider addTarget:self action:@selector(sliderMoved:) forControlEvents:UIControlEventValueChanged];
	[slider addTarget:self action:@selector(sliderReleased:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
	return cell;
}

- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
	if ([PSListController instancesRespondToSelector:_cmd]) [super tableView:table willDisplayCell:cell forRowAtIndexPath:path];
	AODPaintCell(cell);
	UIControl *control = [cell respondsToSelector:@selector(control)] ? ((PSControlTableCell *)cell).control : nil;
	if ([control isKindOfClass:[UISlider class]]) {
		[cell layoutIfNeeded];
		AODFitNumbers(control);
	}
}

- (void)tableView:(UITableView *)table willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
	if ([PSListController instancesRespondToSelector:_cmd]) [super tableView:table willDisplayHeaderView:view forSection:section];
	AODPaintGroupText(view);
}

- (void)tableView:(UITableView *)table willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
	if ([PSListController instancesRespondToSelector:_cmd]) [super tableView:table willDisplayFooterView:view forSection:section];
	AODPaintGroupText(view);
}

- (void)sliderMoved:(UISlider *)slider {
	[_preview dragValue:slider.value forKey:[[_sliders objectForKey:slider] propertyForKey:@"key"]];
}

- (void)sliderReleased:(UISlider *)slider {
	PSSpecifier *specifier = [_sliders objectForKey:slider];
	if (specifier) [super setPreferenceValue:@(slider.value) specifier:specifier];
}

// Đang kéo thanh trượt thì chỉ máy mô phỏng đổi theo, thả tay mới ghi lại và báo cho tweak.
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
	for (UISlider *slider in _sliders.keyEnumerator) {
		if ([_sliders objectForKey:slider] == specifier) {
			if (!slider.tracking) [super setPreferenceValue:value specifier:specifier];
			return;
		}
	}
	[super setPreferenceValue:value specifier:specifier];
	[_preview settingChanged:[specifier propertyForKey:@"key"]];
}

#pragma mark Lần AOD gần nhất

// Tweak ghi lần AOD vừa xong sau khi máy đã mở khoảng 2 giây. Mở máy ra là thấy ngay trang này thì lúc đó chưa có số
// mới, nên đọc lại thêm một lần.
- (void)refreshLastSession {
	[self reloadLastSession];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reloadLastSession) object:nil];
	[self performSelector:@selector(reloadLastSession) withObject:nil afterDelay:3.0];
}

- (void)reloadLastSession {
	PSSpecifier *row = [self specifierForID:@"lastSession"];
	if (row) [self reloadSpecifier:row];
}

- (NSString *)lastSession:(PSSpecifier *)specifier {
	CFPreferencesAppSynchronize(kDomain);
	id session = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("lastSession"), kDomain));
	return [session isKindOfClass:[NSString class]] && [session length] > 0 ? session : @"Chưa có";
}

// Cách chính: yêu cầu iOS tự khởi động lại SpringBoard, không cần đường dẫn nào.
- (void)respring {
	SBSRelaunchAction *action = [SBSRelaunchAction actionWithReason:@"RestartRenderServer" options:SBSRelaunchActionOptionsFadeToBlackTransition targetURL:nil];
	if (action) [[FBSSystemService sharedService] sendActions:[NSSet setWithObject:action] withResult:nil];
	[self performSelector:@selector(respringWithCommand) withObject:nil afterDelay:2.0];
}

// Cách dự phòng, chỉ chạy tới nếu sau 2 giây máy chưa respring. jbroot() tự đổi sang đường dẫn
// ngẫu nhiên của RootHide.
- (void)respringWithCommand {
	const char *sbreload[] = { "sbreload", NULL };
	const char *killall[] = { "killall", "-9", "SpringBoard", NULL };
	pid_t pid = 0;
	if (posix_spawn(&pid, jbroot("/usr/bin/sbreload"), NULL, NULL, (char *const *)sbreload, environ) != 0) {
		posix_spawn(&pid, jbroot("/usr/bin/killall"), NULL, NULL, (char *const *)killall, environ);
	}
}

// Nhật ký nằm trong RAM của SpringBoard: nhờ tweak gửi sang, ghi ra một file .txt tạm rồi mở bảng Chia sẻ.
- (void)exportLog {
	if (_waitingForReport) return;
	_waitingForReport = YES;
	if (!_listening) {
		_listening = YES;
		__weak AODRootListController *weakSelf = self;
		notify_register_dispatch("com.aodx.tweak/reportready", &_reportToken, dispatch_get_main_queue(), ^(int token) {
			[weakSelf reportReady];
		});
	}
	notify_post("com.aodx.tweak/report");
	[self performSelector:@selector(reportMissing) withObject:nil afterDelay:2.0];
}

- (void)reportReady {
	if (!_waitingForReport) return;
	CFPreferencesAppSynchronize(kDomain);
	id report = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("report"), kDomain));
	CFPreferencesSetAppValue(CFSTR("report"), NULL, kDomain);
	CFPreferencesAppSynchronize(kDomain);

	NSURL *file = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:@"Always-On-Screen-nhat-ky.txt"];
	if (![report isKindOfClass:[NSString class]] || ![report writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:NULL]) return;

	_waitingForReport = NO;
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reportMissing) object:nil];
	UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
	share.popoverPresentationController.sourceView = self.view;
	share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1.0, 1.0);
	[self presentViewController:share animated:YES completion:nil];
}

// Đường dự phòng khi không tạo được file: nhờ tweak chép nhật ký vào bộ nhớ tạm.
- (void)reportMissing {
	if (!_waitingForReport) return;
	_waitingForReport = NO;
	notify_post("com.aodx.tweak/copylog");
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Chưa tạo được file"
		message:@"Nhật ký đã được chép vào bộ nhớ tạm. Hãy dán (Paste) vào ghi chú hoặc tin nhắn. Nếu dán ra không có gì, tweak chưa được nạp: hãy Respring rồi thử lại."
		preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)dealloc {
	if (_listening) notify_cancel(_reportToken);
}

@end
