// Cpotify LockScreen & Lyrics Tweak v1.0.3
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMotion/CoreMotion.h>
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
@property (nonatomic, assign) BOOL coverSheetVisible;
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
@property (nonatomic, strong) CMMotionManager *motionManager;
+ (instancetype)shared;
- (void)reloadPrefs;
- (void)reloadNowPlaying;
- (void)setCoverSheetVisible:(BOOL)visible;
@end

// iOS 26 Apple Music Lock Screen style backdrop:
// - Full-screen ambient blurred artwork wash (seamless top/bottom color glow)
// - Crisp hero square artwork / muted MP4 Canvas with soft top & bottom feathered fade
// - Hardware parallax + subtle 3D accelerometer tilt
@interface CpotifyBackdropView : UIView
@property (nonatomic, strong) UIImageView *ambientBgView;
@property (nonatomic, strong) UIVisualEffectView *ambientBlurView;
@property (nonatomic, strong) UIView *heroContainer;
@property (nonatomic, strong) UIImageView *artworkView;
@property (nonatomic, strong) AVQueuePlayer *videoPlayer;
@property (nonatomic, strong) AVPlayerLooper *videoLooper;
@property (nonatomic, strong) AVPlayerLayer *videoLayer;
@property (nonatomic, strong) CAGradientLayer *heroFadeMask;
@property (nonatomic, strong) CAGradientLayer *vignetteLayer;
@property (nonatomic, copy) NSString *loadedArtworkURL;
@property (nonatomic, copy) NSString *loadedCanvasURL;
- (void)applyState:(CpotifyTweakManager *)mgr;
- (void)applyTiltRoll:(double)roll pitch:(double)pitch;
@end

@interface CpotifyLockLyricsView : UIView
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UILabel *primaryLabel;
@property (nonatomic, copy) NSString *targetLine;
@property (nonatomic, assign) NSUInteger shownChars;
@property (nonatomic, strong) NSTimer *typeTimer;
- (void)applyState:(CpotifyTweakManager *)mgr;
@end

@interface CpotifyIslandLyricsView : UIView
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UILabel *lineLabel;
@property (nonatomic, copy) NSString *targetLine;
@property (nonatomic, assign) NSUInteger shownChars;
@property (nonatomic, strong) NSTimer *typeTimer;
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

        // 1. Full-screen ambient color wash (blurred album cover extending top to bottom)
        _ambientBgView = [[UIImageView alloc] initWithFrame:self.bounds];
        _ambientBgView.contentMode = UIViewContentModeScaleAspectFill;
        _ambientBgView.clipsToBounds = YES;
        [self addSubview:_ambientBgView];

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialDark];
        _ambientBlurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _ambientBlurView.frame = self.bounds;
        _ambientBlurView.alpha = 0.92;
        [self addSubview:_ambientBlurView];

        // 2. Crisp hero artwork / Canvas container (feathered softly into ambient top & bottom)
        _heroContainer = [[UIView alloc] initWithFrame:self.bounds];
        _heroContainer.clipsToBounds = YES;
        [self addSubview:_heroContainer];

        _artworkView = [[UIImageView alloc] initWithFrame:_heroContainer.bounds];
        _artworkView.contentMode = UIViewContentModeScaleAspectFill;
        _artworkView.clipsToBounds = YES;
        [_heroContainer addSubview:_artworkView];

        _videoLayer = [AVPlayerLayer layer];
        _videoLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
        _videoLayer.hidden = YES;
        [_heroContainer.layer addSublayer:_videoLayer];

        // Feathered vertical alpha mask so hero art fades smoothly into the blurred top clock & bottom player
        _heroFadeMask = [CAGradientLayer layer];
        _heroFadeMask.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.95].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.85].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor
        ];
        _heroFadeMask.locations = @[@0.0, @0.16, @0.55, @0.78, @1.0];
        _heroContainer.layer.mask = _heroFadeMask;

        // 3. Soft dark vignette for clock & media controls readability
        _vignetteLayer = [CAGradientLayer layer];
        _vignetteLayer.locations = @[@0.0, @0.30, @0.70, @1.0];
        [self.layer addSublayer:_vignetteLayer];

        // Built-in UIKit subtle parallax as baseline
        UIInterpolatingMotionEffect *mx = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"center.x" type:UIInterpolatingMotionEffectTypeTiltAlongHorizontalAxis];
        mx.minimumRelativeValue = @(-18);
        mx.maximumRelativeValue = @(18);
        UIInterpolatingMotionEffect *my = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"center.y" type:UIInterpolatingMotionEffectTypeTiltAlongVerticalAxis];
        my.minimumRelativeValue = @(-12);
        my.maximumRelativeValue = @(12);
        UIMotionEffectGroup *grp = [[UIMotionEffectGroup alloc] init];
        grp.motionEffects = @[mx, my];
        [_heroContainer addMotionEffect:grp];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    _ambientBgView.frame = CGRectInset(b, -30, -30);
    _ambientBlurView.frame = b;

    // Position hero artwork in the upper-middle 78% of screen with extra bleed for 3D tilt
    CGFloat bleedX = 28.0;
    CGFloat bleedY = 24.0;
    CGFloat heroH = b.size.height * 0.78;
    _heroContainer.bounds = CGRectMake(0, 0, b.size.width + bleedX * 2.0, heroH + bleedY * 2.0);
    _heroContainer.center = CGPointMake(b.size.width * 0.5, heroH * 0.5 + 10.0);

    _artworkView.frame = _heroContainer.bounds;
    _videoLayer.frame = _heroContainer.bounds;
    _heroFadeMask.frame = _heroContainer.bounds;
    _vignetteLayer.frame = b;
}

- (void)applyTiltRoll:(double)roll pitch:(double)pitch {
    if (self.alpha < 0.05) return;
    double r = fmax(-0.35, fmin(0.35, roll));
    double p = fmax(-0.35, fmin(0.35, pitch));
    CATransform3D t = CATransform3DIdentity;
    t.m34 = -1.0 / 900.0;
    t = CATransform3DTranslate(t, (CGFloat)(r * 42.0), (CGFloat)(p * 28.0), 0.0);
    t = CATransform3DRotate(t, (CGFloat)(r * 0.22), 0.0, 1.0, 0.0);
    t = CATransform3DRotate(t, (CGFloat)(-p * 0.18), 1.0, 0.0, 0.0);
    t = CATransform3DScale(t, 1.04, 1.04, 1.0);
    _heroContainer.layer.transform = t;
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
        (id)[UIColor colorWithWhite:0.0 alpha:dim * 0.70].CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:dim * 0.22].CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:MIN(0.88, dim + 0.30)].CGColor,
        (id)[UIColor colorWithWhite:0.0 alpha:MIN(0.95, dim + 0.50)].CGColor
    ];

    if (!show) {
        [self stopVideo];
        [UIView animateWithDuration:0.35 animations:^{ self.alpha = 0.0; }];
        return;
    }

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
                    [UIView transitionWithView:strongSelf.artworkView duration:0.45 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
                        strongSelf.artworkView.image = img;
                        strongSelf.ambientBgView.image = img;
                    } completion:nil];
                });
            }] resume];
        }
    }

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

// Single-line synced lyrics pill above the Lock Screen media player with letter-by-letter typewriter animation
@implementation CpotifyLockLyricsView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.alpha = 0.0;
        self.layer.cornerRadius = 16.0;
        self.layer.masksToBounds = YES;
        self.layer.borderWidth = 0.75;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.15].CGColor;

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        _blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _blurView.frame = self.bounds;
        _blurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_blurView];

        _primaryLabel = [[UILabel alloc] init];
        _primaryLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightBold];
        _primaryLabel.textColor = [UIColor whiteColor];
        _primaryLabel.textAlignment = NSTextAlignmentCenter;
        _primaryLabel.numberOfLines = 2;
        _primaryLabel.adjustsFontSizeToFitWidth = YES;
        _primaryLabel.minimumScaleFactor = 0.80;
        [_blurView.contentView addSubview:_primaryLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _primaryLabel.frame = CGRectInset(self.bounds, 14, 6);
}

- (void)startTypewriterFor:(NSString *)line {
    [_typeTimer invalidate];
    _typeTimer = nil;
    _targetLine = [line copy];
    _shownChars = 0;
    if (line.length == 0) {
        _primaryLabel.text = @"";
        return;
    }
    double interval = fmax(0.015, fmin(0.032, 1.15 / (double)line.length));
    __weak typeof(self) weakSelf = self;
    _typeTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer * _Nonnull timer) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s.targetLine) { [timer invalidate]; return; }
        s.shownChars += 1;
        if (s.shownChars >= s.targetLine.length) {
            s.primaryLabel.text = s.targetLine;
            [timer invalidate];
            s.typeTimer = nil;
        } else {
            NSRange rng = [s.targetLine rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, s.shownChars)];
            s.primaryLabel.text = [s.targetLine substringWithRange:rng];
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:_typeTimer forMode:NSRunLoopCommonModes];
}

- (void)applyState:(CpotifyTweakManager *)mgr {
    BOOL show = mgr.enableLockScreenLyrics && mgr.isPlaying && mgr.hasSyncedLyrics && mgr.lyricLine.length > 0 && mgr.coverSheetVisible;
    if (!show) {
        [_typeTimer invalidate];
        _typeTimer = nil;
        [UIView animateWithDuration:0.22 animations:^{ self.alpha = 0.0; }];
        return;
    }
    if (![mgr.lyricLine isEqualToString:_targetLine]) {
        [self startTypewriterFor:mgr.lyricLine];
    }
    [UIView animateWithDuration:0.22 animations:^{ self.alpha = 1.0; }];
    if (self.superview) {
        [self.superview bringSubviewToFront:self];
    }
}

@end

// Compact synced lyrics pill under Dynamic Island with letter-by-letter typewriter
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

- (void)startTypewriterFor:(NSString *)line {
    [_typeTimer invalidate];
    _typeTimer = nil;
    _targetLine = [line copy];
    _shownChars = 0;
    if (line.length == 0) {
        _lineLabel.text = @"";
        return;
    }
    double interval = fmax(0.015, fmin(0.032, 1.15 / (double)line.length));
    __weak typeof(self) weakSelf = self;
    _typeTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer * _Nonnull timer) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s.targetLine) { [timer invalidate]; return; }
        s.shownChars += 1;
        if (s.shownChars >= s.targetLine.length) {
            s.lineLabel.text = s.targetLine;
            [timer invalidate];
            s.typeTimer = nil;
        } else {
            NSRange rng = [s.targetLine rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, s.shownChars)];
            s.lineLabel.text = [s.targetLine substringWithRange:rng];
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:_typeTimer forMode:NSRunLoopCommonModes];
}

- (void)applyState:(CpotifyTweakManager *)mgr {
    // Only show under Dynamic Island when unlocked (not duplicating Lock Screen pill)
    BOOL show = mgr.enableIslandLyrics && mgr.isPlaying && mgr.hasSyncedLyrics && mgr.lyricLine.length > 0 && !mgr.coverSheetVisible;
    if (!show) {
        [_typeTimer invalidate];
        _typeTimer = nil;
        [UIView animateWithDuration:0.20 animations:^{ self.alpha = 0.0; }];
        return;
    }
    if (![mgr.lyricLine isEqualToString:_targetLine]) {
        [self startTypewriterFor:mgr.lyricLine];
    }
    [UIView animateWithDuration:0.20 animations:^{ self.alpha = 1.0; }];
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
        _coverSheetVisible = YES;
        _backdropViews = [NSHashTable weakObjectsHashTable];
        _lockLyricsViews = [NSHashTable weakObjectsHashTable];
        _islandLyricsViews = [NSHashTable weakObjectsHashTable];
        _motionManager = [[CMMotionManager alloc] init];
        _motionManager.deviceMotionUpdateInterval = 1.0 / 45.0;
        [self reloadPrefs];
        [self reloadNowPlaying];
    }
    return self;
}

- (void)updateMotionTracking {
    BOOL wantMotion = _coverSheetVisible && _enableCanvasWallpaper && _isPlaying;
    if (wantMotion) {
        if (!_motionManager.isDeviceMotionActive && _motionManager.isDeviceMotionAvailable) {
            __weak typeof(self) weakSelf = self;
            [_motionManager startDeviceMotionUpdatesToQueue:[NSOperationQueue mainQueue] withHandler:^(CMDeviceMotion * _Nullable motion, NSError * _Nullable error) {
                __strong typeof(weakSelf) s = weakSelf;
                if (!s || !motion || error) return;
                // Gravity x/y gives smooth tilt angles independent of compass drift
                double roll = motion.gravity.x;
                double pitch = motion.gravity.y + 0.55; // neutral handheld angle
                for (CpotifyBackdropView *v in [s.backdropViews allObjects]) {
                    [v applyTiltRoll:roll pitch:pitch];
                }
            }];
        }
    } else {
        if (_motionManager.isDeviceMotionActive) {
            [_motionManager stopDeviceMotionUpdates];
        }
    }
}

- (void)setCoverSheetVisible:(BOOL)visible {
    if (_coverSheetVisible == visible) return;
    _coverSheetVisible = visible;
    [self updateMotionTracking];
    [self notifyViews];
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
    [self updateMotionTracking];
    [self notifyViews];
}

- (void)reloadNowPlaying {
    NSData *data = [NSData dataWithContentsOfFile:kNowPlayingPathJB];
    if (!data) data = [NSData dataWithContentsOfFile:kNowPlayingPathTmp];
    if (!data) {
        _isPlaying = NO;
        [self updateMotionTracking];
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
    [self updateMotionTracking];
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

// ---- Runtime Swizzling for iOS 17 SpringBoard ----

static IMP origCSViewDidLoad = NULL;
static IMP origCSViewDidLayout = NULL;
static IMP origCSViewWillAppear = NULL;
static IMP origCSViewDidDisappear = NULL;

static const NSInteger kTagBackdrop = 0xC9071F1;
static const NSInteger kTagLockLyrics = 0xC9071F2;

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
        CGFloat pillW = MIN(b.size.width - 36.0, 360.0);
        CGFloat pillH = 48.0;
        CGFloat y = MAX(140.0, b.size.height - 375.0);
        CpotifyLockLyricsView *lv = [[CpotifyLockLyricsView alloc] initWithFrame:CGRectMake((b.size.width - pillW) * 0.5, y, pillW, pillH)];
        lv.tag = kTagLockLyrics;
        lv.layer.zPosition = 9999;
        [self.view addSubview:lv];
        [[CpotifyTweakManager shared].lockLyricsViews addObject:lv];
        [lv applyState:[CpotifyTweakManager shared]];
    }
}

static void cpotify_cs_viewWillAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (origCSViewWillAppear) ((void (*)(id, SEL, BOOL))origCSViewWillAppear)(self, _cmd, animated);
    [[CpotifyTweakManager shared] setCoverSheetVisible:YES];
}

static void cpotify_cs_viewDidDisappear(UIViewController *self, SEL _cmd, BOOL animated) {
    if (origCSViewDidDisappear) ((void (*)(id, SEL, BOOL))origCSViewDidDisappear)(self, _cmd, animated);
    [[CpotifyTweakManager shared] setCoverSheetVisible:NO];
}

static void cpotify_cs_viewDidLayout(UIViewController *self, SEL _cmd) {
    if (origCSViewDidLayout) ((void (*)(id, SEL))origCSViewDidLayout)(self, _cmd);
    if (!self.view) return;
    CGRect b = self.view.bounds;
    UIView *bg = [self.view viewWithTag:kTagBackdrop];
    if (bg) bg.frame = b;
    UIView *lv = [self.view viewWithTag:kTagLockLyrics];
    if (lv) {
        CGFloat pillW = MIN(b.size.width - 36.0, 360.0);
        CGFloat pillH = 48.0;
        // Positioned right above the Lock Screen media player (green line on user's screenshot)
        CGFloat y = MAX(140.0, b.size.height - 375.0);
        lv.frame = CGRectMake((b.size.width - pillW) * 0.5, y, pillW, pillH);
        [self.view bringSubviewToFront:lv];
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
        [@"loaded-1.0.3\n" writeToFile:@"/tmp/cpotify_tweak_loaded.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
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
        hookMethod(csClass, @selector(viewWillAppear:), (IMP)cpotify_cs_viewWillAppear, &origCSViewWillAppear);
        hookMethod(csClass, @selector(viewDidDisappear:), (IMP)cpotify_cs_viewDidDisappear, &origCSViewDidDisappear);
    }
}
