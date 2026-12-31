#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static NSString * const kNowPlayingPathJB = @"/var/jb/var/mobile/Library/Caches/cpotify_nowplaying.json";
static NSString * const kNowPlayingPathTmp = @"/tmp/cpotify_nowplaying.json";
static NSString * const kPrefsPathJB = @"/var/jb/var/mobile/Library/Preferences/club.legitplayer.cpotifytweak.plist";
static NSString * const kPrefsPathFallback = @"/var/mobile/Library/Preferences/club.legitplayer.cpotifytweak.plist";

static NSString *cpotifyProxiedURL(NSString *raw) {
    if (!raw || raw.length == 0) return @"";
    if ([raw hasPrefix:@"https://i.scdn.co/"]) {
        return [@"https://cpotify.legitplayer.club/img/" stringByAppendingString:[raw substringFromIndex:18]];
    }
    if ([raw hasPrefix:@"https://mosaic.scdn.co/"]) {
        return [@"https://cpotify.legitplayer.club/mosaic/" stringByAppendingString:[raw substringFromIndex:23]];
    }
    return raw;
}

@class CpotifyIslandLyricsView;

@interface CpotifyTweakManager : NSObject
@property (nonatomic, assign) BOOL enableCanvasWallpaper;
@property (nonatomic, assign) BOOL enableVideoCanvas;
@property (nonatomic, assign) BOOL enableLockScreenLyrics;
@property (nonatomic, assign) BOOL enableIslandLyrics;
@property (nonatomic, assign) CGFloat wallpaperDim;

@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) BOOL hasSyncedLyrics;
@property (nonatomic, copy) NSString *trackId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *artworkURL;
@property (nonatomic, copy) NSString *canvasURL;
@property (nonatomic, copy) NSString *lyricLine;
@property (nonatomic, copy) NSString *nextLyricLine;

@property (nonatomic, strong) NSHashTable<UIView *> *backdropViews;
@property (nonatomic, strong) NSHashTable<UIView *> *lockLyricsViews;
@property (nonatomic, strong) NSHashTable<UIView *> *islandLyricsViews;
@property (nonatomic, strong) UIWindow *islandWindow;
@property (nonatomic, strong) CpotifyIslandLyricsView *floatingIslandView;
+ (instancetype)shared;
- (void)reloadPrefs;
- (void)reloadNowPlaying;
@end

@interface CpotifyBackdropView : UIView
@property (nonatomic, strong) UIImageView *artworkView;
@property (nonatomic, strong) AVQueuePlayer *videoPlayer;
@property (nonatomic, strong) AVPlayerLooper *videoLooper;
@property (nonatomic, strong) AVPlayerLayer *videoLayer;
@property (nonatomic, strong) CAGradientLayer *vignetteLayer;
@property (nonatomic, copy) NSString *loadedArtworkURL;
@property (nonatomic, copy) NSString *loadedCanvasURL;
- (void)applyState:(CpotifyTweakManager *)mgr;
@end

@interface CpotifyLockLyricsView : UIView
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UILabel *primaryLabel;
@property (nonatomic, strong) UILabel *secondaryLabel;
@property (nonatomic, copy) NSString *lastLine;
- (void)applyState:(CpotifyTweakManager *)mgr;
@end

@interface CpotifyIslandLyricsView : UIView
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UILabel *lineLabel;
@property (nonatomic, copy) NSString *lastLine;
- (void)applyState:(CpotifyTweakManager *)mgr;
@end

@implementation CpotifyBackdropView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        self.alpha = 0.0;
        self.backgroundColor = [UIColor blackColor];

        _artworkView = [[UIImageView alloc] initWithFrame:self.bounds];
        _artworkView.contentMode = UIViewContentModeScaleAspectFill;
        _artworkView.clipsToBounds = YES;
        _artworkView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_artworkView];

        _videoLayer = [AVPlayerLayer layer];
        _videoLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
        _videoLayer.hidden = YES;
        [self.layer addSublayer:_videoLayer];

        _vignetteLayer = [CAGradientLayer layer];
        _vignetteLayer.colors = @[
            (id)[UIColor colorWithWhite:0.0 alpha:0.30].CGColor,
            (id)[UIColor colorWithWhite:0.0 alpha:0.12].CGColor,
            (id)[UIColor colorWithWhite:0.0 alpha:0.65].CGColor,
            (id)[UIColor colorWithWhite:0.0 alpha:0.88].CGColor
        ];
        _vignetteLayer.locations = @[@0.0, @0.38, @0.72, @1.0];
        [self.layer addSublayer:_vignetteLayer];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _artworkView.frame = self.bounds;
    _videoLayer.frame = self.bounds;
    _vignetteLayer.frame = self.bounds;
}

- (void)stopVideo {
    [_videoPlayer pause];
    _videoLooper = nil;
    _videoPlayer = nil;
    _videoLayer.player = nil;
    _videoLayer.hidden = YES;
    _loadedCanvasURL = nil;
}

- (void)applyState:(CpotifyTweakManager *)mgr {
    BOOL show = mgr.enableCanvasWallpaper && mgr.isPlaying && (mgr.artworkURL.length > 0 || mgr.canvasURL.length > 0);
    CGFloat dim = MAX(0.10, MIN(0.80, mgr.wallpaperDim));
    _vignetteLayer.colors = @[
        (id)[UIColor colorWithWhite:0.0 alpha:dim * 0.85].CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:dim * 0.35].CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:MIN(0.90, dim + 0.32)].CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:MIN(0.96, dim + 0.52)].CGColor
    ];

    if (!show) {
        [self stopVideo];
        [UIView animateWithDuration:0.35 animations:^{ self.alpha = 0.0; }];
        return;
    }

    // Load artwork image (always as base / fallback, proxied through cpotify.legitplayer.club)
    NSString *artSrc = cpotifyProxiedURL(mgr.artworkURL);
    if (artSrc.length > 0 && ![artSrc isEqualToString:_loadedArtworkURL]) {
        _loadedArtworkURL = [artSrc copy];
        NSURL *u = [NSURL URLWithString:artSrc];
        if (u) {
            __weak typeof(self) weakSelf = self;
            NSString *expected = _loadedArtworkURL;
            [[[NSURLSession sharedSession] dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
                if (!data || err) return;
                UIImage *img = [UIImage imageWithData:data];
                if (!img) return;
                dispatch_async(dispatch_get_main_queue(), ^{
                    __strong typeof(weakSelf) strongSelf = weakSelf;
                    if (!strongSelf || ![strongSelf.loadedArtworkURL isEqualToString:expected]) return;
                    [UIView transitionWithView:strongSelf.artworkView duration:0.4 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
                        strongSelf.artworkView.image = img;
                    } completion:nil];
                });
            }] resume];
        }
    }

    // Load muted looping MP4 Canvas if available and enabled
    if (mgr.enableVideoCanvas && mgr.canvasURL.length > 0) {
        if (![mgr.canvasURL isEqualToString:_loadedCanvasURL]) {
            [self stopVideo];
            NSURL *vurl = [NSURL URLWithString:mgr.canvasURL];
            if (vurl) {
                _loadedCanvasURL = [mgr.canvasURL copy];
                AVPlayerItem *item = [AVPlayerItem playerItemWithURL:vurl];
                _videoPlayer = [AVQueuePlayer queuePlayerWithItems:@[]];
                _videoPlayer.muted = YES;
                _videoPlayer.actionAtItemEnd = AVPlayerActionAtItemEndNone;
                if ([_videoPlayer respondsToSelector:@selector(setPreventsDisplaySleepDuringVideoPlayback:)]) {
                    _videoPlayer.preventsDisplaySleepDuringVideoPlayback = NO;
                }
                _videoLooper = [AVPlayerLooper playerLooperWithPlayer:_videoPlayer templateItem:item];
                _videoLayer.player = _videoPlayer;
                _videoLayer.hidden = NO;
                [_videoPlayer play];
            }
        } else if (_videoPlayer && _videoPlayer.rate == 0.0) {
            [_videoPlayer play];
        }
    } else {
        [self stopVideo];
    }

    [UIView animateWithDuration:0.4 animations:^{ self.alpha = 1.0; }];
}

@end

@implementation CpotifyLockLyricsView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.alpha = 0.0;
        self.layer.cornerRadius = 18.0;
        self.layer.masksToBounds = YES;
        self.layer.borderWidth = 0.75;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _blurView.frame = self.bounds;
        _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_blurView];

        _primaryLabel = [[UILabel alloc] init];
        _primaryLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightBold];
        _primaryLabel.textColor = [UIColor whiteColor];
        _primaryLabel.textAlignment = NSTextAlignmentCenter;
        _primaryLabel.numberOfLines = 2;
        [_blurView.contentView addSubview:_primaryLabel];

        _secondaryLabel = [[UILabel alloc] init];
        _secondaryLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
        _secondaryLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
        _secondaryLabel.textAlignment = NSTextAlignmentCenter;
        _secondaryLabel.numberOfLines = 1;
        [_blurView.contentView addSubview:_secondaryLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    _primaryLabel.frame = CGRectMake(14, 8, w - 28, h * 0.56);
    _secondaryLabel.frame = CGRectMake(14, h * 0.62, w - 28, h * 0.30);
}

- (void)applyState:(CpotifyTweakManager *)mgr {
    BOOL show = mgr.enableLockScreenLyrics && mgr.isPlaying && mgr.hasSyncedLyrics && mgr.lyricLine.length > 0;
    if (!show) {
        [UIView animateWithDuration:0.25 animations:^{ self.alpha = 0.0; }];
        return;
    }
    if (![mgr.lyricLine isEqualToString:_lastLine]) {
        _lastLine = [mgr.lyricLine copy];
        [UIView transitionWithView:self duration:0.22 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
            self.primaryLabel.text = mgr.lyricLine;
            self.secondaryLabel.text = mgr.nextLyricLine ?: @"";
        } completion:nil];
    }
    [UIView animateWithDuration:0.25 animations:^{ self.alpha = 1.0; }];
    if (self.superview) {
        [self.superview bringSubviewToFront:self];
    }
}

@end

@implementation CpotifyIslandLyricsView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.alpha = 0.0;
        self.layer.cornerRadius = 14.0;
        self.layer.masksToBounds = YES;
        self.layer.borderWidth = 0.7;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _blurView.frame = self.bounds;
        _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_blurView];

        _lineLabel = [[UILabel alloc] init];
        _lineLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
        _lineLabel.textColor = [UIColor whiteColor];
        _lineLabel.textAlignment = NSTextAlignmentCenter;
        _lineLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_blurView.contentView addSubview:_lineLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _lineLabel.frame = CGRectInset(self.bounds, 12, 4);
}

- (void)applyState:(CpotifyTweakManager *)mgr {
    BOOL show = mgr.enableIslandLyrics && mgr.isPlaying && mgr.hasSyncedLyrics && mgr.lyricLine.length > 0;
    if (!show) {
        [UIView animateWithDuration:0.22 animations:^{ self.alpha = 0.0; }];
        return;
    }
    if (![mgr.lyricLine isEqualToString:_lastLine]) {
        _lastLine = [mgr.lyricLine copy];
        [UIView transitionWithView:self.lineLabel duration:0.20 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
            self.lineLabel.text = mgr.lyricLine;
        } completion:nil];
    }
    [UIView animateWithDuration:0.22 animations:^{ self.alpha = 1.0; }];
}

@end

@implementation CpotifyTweakManager

+ (instancetype)shared {
    static CpotifyTweakManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [[CpotifyTweakManager alloc] init]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _enableCanvasWallpaper = YES;
        _enableVideoCanvas = YES;
        _enableLockScreenLyrics = YES;
        _enableIslandLyrics = YES;
        _wallpaperDim = 0.35;
        _backdropViews = [NSHashTable weakObjectsHashTable];
        _lockLyricsViews = [NSHashTable weakObjectsHashTable];
        _islandLyricsViews = [NSHashTable weakObjectsHashTable];
        [self reloadPrefs];
        [self reloadNowPlaying];
    }
    return self;
}

- (void)reloadPrefs {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:kPrefsPathJB];
    if (!dict) dict = [NSDictionary dictionaryWithContentsOfFile:kPrefsPathFallback];
    if (dict) {
        if (dict[@"enableCanvasWallpaper"]) _enableCanvasWallpaper = [dict[@"enableCanvasWallpaper"] boolValue];
        if (dict[@"enableVideoCanvas"]) _enableVideoCanvas = [dict[@"enableVideoCanvas"] boolValue];
        if (dict[@"enableLockScreenLyrics"]) _enableLockScreenLyrics = [dict[@"enableLockScreenLyrics"] boolValue];
        if (dict[@"enableIslandLyrics"]) _enableIslandLyrics = [dict[@"enableIslandLyrics"] boolValue];
        if (dict[@"wallpaperDim"]) _wallpaperDim = [dict[@"wallpaperDim"] doubleValue];
    }
    [self notifyViews];
}

- (void)reloadNowPlaying {
    NSData *data = [NSData dataWithContentsOfFile:kNowPlayingPathJB];
    if (!data) data = [NSData dataWithContentsOfFile:kNowPlayingPathTmp];
    if (!data) {
        _isPlaying = NO;
        [self notifyViews];
        return;
    }
    NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:[NSDictionary class]]) return;

    NSTimeInterval updated = [obj[@"updated_at"] doubleValue];
    BOOL stale = (updated > 0) && ([[NSDate date] timeIntervalSince1970] - updated > 120.0);

    _isPlaying = !stale && [obj[@"is_playing"] boolValue];
    _hasSyncedLyrics = [obj[@"has_synced_lyrics"] boolValue];
    _trackId = [obj[@"track_id"] isKindOfClass:[NSString class]] ? obj[@"track_id"] : @"";
    _title = [obj[@"title"] isKindOfClass:[NSString class]] ? obj[@"title"] : @"";
    _artist = [obj[@"artist"] isKindOfClass:[NSString class]] ? obj[@"artist"] : @"";
    _artworkURL = [obj[@"artwork_url"] isKindOfClass:[NSString class]] ? obj[@"artwork_url"] : @"";
    _canvasURL = [obj[@"canvas_url"] isKindOfClass:[NSString class]] ? obj[@"canvas_url"] : @"";
    _lyricLine = [obj[@"lyric_line"] isKindOfClass:[NSString class]] ? obj[@"lyric_line"] : @"";
    _nextLyricLine = [obj[@"next_lyric_line"] isKindOfClass:[NSString class]] ? obj[@"next_lyric_line"] : @"";
    [self notifyViews];
}

- (void)ensureIslandWindow {
    if (_islandWindow) return;
    UIWindowScene *targetScene = nil;
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if ([sc isKindOfClass:[UIWindowScene class]]) {
            targetScene = (UIWindowScene *)sc;
            if (sc.activationState == UISceneActivationStateForegroundActive) break;
        }
    }
    CGRect bounds = [UIScreen mainScreen].bounds;
    UIWindow *win = targetScene ? [[UIWindow alloc] initWithWindowScene:targetScene] : [[UIWindow alloc] initWithFrame:bounds];
    win.frame = CGRectMake(0, 0, bounds.size.width, 110);
    win.windowLevel = UIWindowLevelStatusBar + 500.0;
    win.backgroundColor = [UIColor clearColor];
    win.userInteractionEnabled = NO;
    win.hidden = NO;

    CGFloat w = MIN(bounds.size.width - 36.0, 320.0);
    CpotifyIslandLyricsView *iv = [[CpotifyIslandLyricsView alloc] initWithFrame:CGRectMake((bounds.size.width - w) * 0.5, 58.0, w, 30.0)];
    [win addSubview:iv];
    _islandWindow = win;
    _floatingIslandView = iv;
    [_islandLyricsViews addObject:iv];
}

- (void)notifyViews {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ensureIslandWindow];
        for (CpotifyBackdropView *v in [self.backdropViews allObjects]) {
            [v applyState:self];
        }
        for (CpotifyLockLyricsView *v in [self.lockLyricsViews allObjects]) {
            [v applyState:self];
        }
        for (CpotifyIslandLyricsView *v in [self.islandLyricsViews allObjects]) {
            [v applyState:self];
        }
    });
}

@end

// ---- Runtime Swizzling for iOS 17 SpringBoard (CSCoverSheetViewController & SBUISystemApertureViewController) ----

static IMP origCSViewDidLoad = NULL;
static IMP origCSViewDidLayout = NULL;
static IMP origSAViewDidLoad = NULL;
static IMP origSAViewDidLayout = NULL;

static const NSInteger kTagBackdrop = 0xC9071F1;
static const NSInteger kTagLockLyrics = 0xC9071F2;
static const NSInteger kTagIslandLyrics = 0xC9071F3;

static void cpotify_cs_viewDidLoad(UIViewController *self, SEL _cmd) {
    if (origCSViewDidLoad) ((void (*)(id, SEL))origCSViewDidLoad)(self, _cmd);
    if (!self.view) return;

    if (![self.view viewWithTag:kTagBackdrop]) {
        CpotifyBackdropView *bg = [[CpotifyBackdropView alloc] initWithFrame:self.view.bounds];
        bg.tag = kTagBackdrop;
        bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view insertSubview:bg atIndex:0];
        [[CpotifyTweakManager shared].backdropViews addObject:bg];
        [bg applyState:[CpotifyTweakManager shared]];
    }

    if (![self.view viewWithTag:kTagLockLyrics]) {
        CGRect b = self.view.bounds;
        CpotifyLockLyricsView *lv = [[CpotifyLockLyricsView alloc] initWithFrame:CGRectMake(20, MAX(120, b.size.height - 295), b.size.width - 40, 62)];
        lv.tag = kTagLockLyrics;
        lv.layer.zPosition = 9999;
        [self.view addSubview:lv];
        [[CpotifyTweakManager shared].lockLyricsViews addObject:lv];
        [lv applyState:[CpotifyTweakManager shared]];
    }
}

static void cpotify_cs_viewDidLayout(UIViewController *self, SEL _cmd) {
    if (origCSViewDidLayout) ((void (*)(id, SEL))origCSViewDidLayout)(self, _cmd);
    if (!self.view) return;
    CGRect b = self.view.bounds;
    UIView *bg = [self.view viewWithTag:kTagBackdrop];
    if (bg) bg.frame = b;
    UIView *lv = [self.view viewWithTag:kTagLockLyrics];
    if (lv) {
        CGFloat pillW = MIN(b.size.width - 36.0, 380.0);
        CGFloat pillH = 62.0;
        CGFloat y = MAX(140.0, b.size.height - 305.0);
        lv.frame = CGRectMake((b.size.width - pillW) * 0.5, y, pillW, pillH);
        [self.view bringSubviewToFront:lv];
    }
}

static void cpotify_sa_viewDidLoad(UIViewController *self, SEL _cmd) {
    if (origSAViewDidLoad) ((void (*)(id, SEL))origSAViewDidLoad)(self, _cmd);
    if (!self.view) return;
    if (![self.view viewWithTag:kTagIslandLyrics]) {
        CGRect b = self.view.bounds;
        CpotifyIslandLyricsView *iv = [[CpotifyIslandLyricsView alloc] initWithFrame:CGRectMake(24, 56, MAX(220, b.size.width - 48), 30)];
        iv.tag = kTagIslandLyrics;
        [self.view addSubview:iv];
        [[CpotifyTweakManager shared].islandLyricsViews addObject:iv];
        [iv applyState:[CpotifyTweakManager shared]];
    }
}

static void cpotify_sa_viewDidLayout(UIViewController *self, SEL _cmd) {
    if (origSAViewDidLayout) ((void (*)(id, SEL))origSAViewDidLayout)(self, _cmd);
    if (!self.view) return;
    UIView *iv = [self.view viewWithTag:kTagIslandLyrics];
    if (iv) {
        CGRect b = self.view.bounds;
        CGFloat w = MIN(b.size.width - 40.0, 320.0);
        iv.frame = CGRectMake((b.size.width - w) * 0.5, 58.0, w, 30.0);
    }
}

static void onDarwinNowPlaying(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    [[CpotifyTweakManager shared] reloadNowPlaying];
}

static void onDarwinPrefs(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    [[CpotifyTweakManager shared] reloadPrefs];
}

static void hookMethod(Class cls, SEL sel, IMP replacement, IMP *origOut) {
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    *origOut = method_setImplementation(m, replacement);
}

__attribute__((constructor))
static void CpotifyTweakInit(void) {
    @autoreleasepool {
        [@"loaded\n" writeToFile:@"/tmp/cpotify_tweak_loaded.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            onDarwinNowPlaying,
            CFSTR("club.legitplayer.cpotify.nowplaying"),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            NULL,
            onDarwinPrefs,
            CFSTR("club.legitplayer.cpotify.prefsChanged"),
            NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately
        );

        Class csClass = NSClassFromString(@"CSCoverSheetViewController");
        hookMethod(csClass, @selector(viewDidLoad), (IMP)cpotify_cs_viewDidLoad, &origCSViewDidLoad);
        hookMethod(csClass, @selector(viewDidLayoutSubviews), (IMP)cpotify_cs_viewDidLayout, &origCSViewDidLayout);

        Class saClass = NSClassFromString(@"SBUISystemApertureViewController");
        hookMethod(saClass, @selector(viewDidLoad), (IMP)cpotify_sa_viewDidLoad, &origSAViewDidLoad);
        hookMethod(saClass, @selector(viewDidLayoutSubviews), (IMP)cpotify_sa_viewDidLayout, &origSAViewDidLayout);
    }
}
