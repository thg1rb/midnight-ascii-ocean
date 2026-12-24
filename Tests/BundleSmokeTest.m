#import <AppKit/AppKit.h>
#import <ScreenSaver/ScreenSaver.h>

static void Pump(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (until.timeIntervalSinceNow > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:
         [NSDate dateWithTimeIntervalSinceNow:0.015]];
    }
}

static NSData *Snapshot(NSView *view) {
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

// Wall-clock seconds and battery readings may change even when the wave
// animator is stopped. Compare only the rendered water when testing stop.
static NSData *SnapshotOcean(NSView *view) {
    NSBitmapImageRep *bitmap = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:bitmap];
    CGImageRef image = bitmap.CGImage;
    size_t width = CGImageGetWidth(image);
    size_t height = CGImageGetHeight(image);
    CGImageRef water = CGImageCreateWithImageInRect(image, CGRectMake(0, height / 2, width, height - height / 2));
    NSBitmapImageRep *crop = [[NSBitmapImageRep alloc] initWithCGImage:water];
    CGImageRelease(water);
    return [crop representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

static void CollectControls(NSView *view, NSMutableArray<NSSlider *> *sliders,
                            NSMutableDictionary<NSString *, NSButton *> *buttons) {
    if ([view isKindOfClass:NSSlider.class]) [sliders addObject:(NSSlider *)view];
    if ([view isKindOfClass:NSButton.class]) buttons[((NSButton *)view).title] = (NSButton *)view;
    for (NSView *child in view.subviews) CollectControls(child, sliders, buttons);
}

static NSPopUpButton *FindPopUp(NSView *view, NSString *label) {
    if ([view isKindOfClass:NSPopUpButton.class] &&
        [[(NSPopUpButton *)view accessibilityLabel] isEqualToString:label]) return (NSPopUpButton *)view;
    for (NSView *child in view.subviews) {
        NSPopUpButton *match = FindPopUp(child, label);
        if (match) return match;
    }
    return nil;
}

static NSSegmentedControl *FindSections(NSView *view) {
    if ([view isKindOfClass:NSSegmentedControl.class] &&
        [[(NSSegmentedControl *)view accessibilityLabel] isEqualToString:@"Settings section"]) return (NSSegmentedControl *)view;
    for (NSView *child in view.subviews) {
        NSSegmentedControl *match = FindSections(child);
        if (match) return match;
    }
    return nil;
}

static NSView *FindView(NSView *view, NSString *identifier) {
    if ([view.identifier isEqualToString:identifier]) return view;
    for (NSView *child in view.subviews) {
        NSView *match = FindView(child, identifier);
        if (match) return match;
    }
    return nil;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 3) return 1;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSString *path = [NSString stringWithUTF8String:argv[1]];
        NSString *output = [NSString stringWithUTF8String:argv[2]];
        NSBundle *bundle = [NSBundle bundleWithPath:path];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) {
            NSLog(@"Could not load bundle: %@", error);
            return 2;
        }
        Class principal = bundle.principalClass;
        if (![principal isSubclassOfClass:ScreenSaverView.class]) return 3;
        ScreenSaverView *saver = [[principal alloc] initWithFrame:NSMakeRect(0, 0, 960, 620) isPreview:NO];
        NSWindow *host = [[NSWindow alloc] initWithContentRect:saver.frame
                                                    styleMask:NSWindowStyleMaskTitled
                                                      backing:NSBackingStoreBuffered defer:NO];
        host.title = @"Screen Saver Test";
        host.contentView = saver;
        [host center];
        [host orderFront:nil];
        [saver startAnimation];
        // Reproduce the legacy host supplying the dimensions of a different screen.
        NSView *container = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 960, 620)];
        host.contentView = container;
        saver.frame = NSMakeRect(0, 0, 1800, 1169);
        [container addSubview:saver];
        [saver startAnimation];
        Pump(0.25);
        if (!NSEqualSizes(saver.bounds.size, container.bounds.size)) return 15;
        NSData *first = Snapshot(saver);
        Pump(0.55);
        NSData *second = Snapshot(saver);
        if (!first || !second || [first isEqualToData:second] || !saver.isAnimating) return 4;
        [second writeToFile:[output stringByAppendingPathComponent:@"bundle-preview.png"] atomically:YES];

        [saver stopAnimation];
        if (saver.isAnimating) return 5;
        NSData *stopped = SnapshotOcean(saver);
        Pump(0.2);
        if (![stopped isEqualToData:SnapshotOcean(saver)]) return 6;

        if (!saver.hasConfigureSheet || !saver.configureSheet) return 7;
        NSWindow *sheet = saver.configureSheet;
        [host beginSheet:sheet completionHandler:nil];
        Pump(0.15);
        NSMutableArray *sliders = [NSMutableArray array];
        NSMutableDictionary *buttons = [NSMutableDictionary dictionary];
        CollectControls(sheet.contentView, sliders, buttons);
        NSPopUpButton *format = FindPopUp(sheet.contentView, @"Clock format");
        NSPopUpButton *preset = FindPopUp(sheet.contentView, @"Preset");
        NSPopUpButton *theme = FindPopUp(sheet.contentView, @"Color theme");
        NSView *livePreview = FindView(sheet.contentView, @"ocean-live-preview");
        NSPopUpButton *sky = FindPopUp(sheet.contentView, @"Dynamic Sky");
        NSPopUpButton *clockPosition = FindPopUp(sheet.contentView, @"Clock position");
        if (!preset || !theme || !livePreview || !sky || !clockPosition || !buttons[@"Show seconds"] || !buttons[@"Show date"]) return 18;
        NSInteger originalSky = sky.indexOfSelectedItem;
        NSInteger originalPosition = clockPosition.indexOfSelectedItem;
        [sky selectItemAtIndex:4];
        [NSApp sendAction:sky.action to:sky.target from:sky];
        [clockPosition selectItemAtIndex:2];
        [NSApp sendAction:clockPosition.action to:clockPosition.target from:clockPosition];
        NSSegmentedControl *sections = FindSections(sheet.contentView);
        if (!sections || sections.segmentCount != 5) return 23;
        sections.selectedSegment = 1;
        [NSApp sendAction:sections.action to:sections.target from:sections];
        Pump(0.08);
        if (sky.isHiddenOrHasHiddenAncestor) return 24;
        [Snapshot(sheet.contentView) writeToFile:[output stringByAppendingPathComponent:@"settings-sky.png"] atomically:YES];
        sections.selectedSegment = 2;
        [NSApp sendAction:sections.action to:sections.target from:sections];
        Pump(0.08);
        if (clockPosition.isHiddenOrHasHiddenAncestor) return 25;
        [Snapshot(sheet.contentView) writeToFile:[output stringByAppendingPathComponent:@"settings-clock.png"] atomically:YES];
        sections.selectedSegment = 0;
        [NSApp sendAction:sections.action to:sections.target from:sections];
        NSData *previewFirst = Snapshot(livePreview);
        Pump(0.3);
        if (!previewFirst || [previewFirst isEqualToData:Snapshot(livePreview)]) return 19;
        // Change a preset and inspect the draft before cancellation. No preferences are saved.
        NSInteger rainIndex = [preset indexOfItemWithTitle:@"Rainy Ocean"];
        if (rainIndex < 0) return 20;
        [preset selectItemAtIndex:rainIndex];
        [NSApp sendAction:preset.action to:preset.target from:preset];
        Pump(0.12);
        if (![[theme titleOfSelectedItem] isEqualToString:@"Deep Ocean"] ||
            ![[FindPopUp(sheet.contentView, @"Atmosphere") titleOfSelectedItem] isEqualToString:@"Rain"]) return 21;
        [Snapshot(sheet.contentView) writeToFile:[output stringByAppendingPathComponent:@"settings-preview-rain.png"] atomically:YES];
        [(NSButton *)buttons[@"Cancel"] performClick:nil];
        Pump(0.15);
        sheet = saver.configureSheet;
        [host beginSheet:sheet completionHandler:nil];
        Pump(0.15);
        [sliders removeAllObjects];
        [buttons removeAllObjects];
        CollectControls(sheet.contentView, sliders, buttons);
        format = FindPopUp(sheet.contentView, @"Clock format");
        theme = FindPopUp(sheet.contentView, @"Color theme");
        if (!buttons[@"Show clock"] || !buttons[@"Show battery status"] || !format ||
            !buttons[@"Dynamic Weather"] || !buttons[@"Synchronize wave motion across displays"] ||
            !buttons[@"Reduce frame rate on battery or in Low Power Mode"]) return 16;
        if (sliders.count != 4 || !buttons[@"Done"] || !buttons[@"Restore Defaults"] || !buttons[@"Cancel"]) return 8;
        sky = FindPopUp(sheet.contentView, @"Dynamic Sky");
        clockPosition = FindPopUp(sheet.contentView, @"Clock position");
        if (sky.indexOfSelectedItem != originalSky || clockPosition.indexOfSelectedItem != originalPosition) return 22;
        NSArray *originalValues = [sliders valueForKey:@"doubleValue"];
        NSInteger originalSeconds = [buttons[@"Show seconds"] state];
        NSInteger originalDate = [buttons[@"Show date"] state];
        NSInteger originalStyle = FindPopUp(sheet.contentView, @"Clock style").indexOfSelectedItem;
        NSInteger originalColor = FindPopUp(sheet.contentView, @"Clock color").indexOfSelectedItem;
        NSInteger originalClock = [buttons[@"Show clock"] state];
        NSInteger originalBattery = [buttons[@"Show battery status"] state];
        NSInteger originalFormat = format.indexOfSelectedItem;
        NSInteger originalTheme = theme.indexOfSelectedItem;
        [theme selectItemAtIndex:2];
        [NSApp sendAction:theme.action to:theme.target from:theme];
        [(NSButton *)buttons[@"Show clock"] setState:NSControlStateValueOn];
        [(NSButton *)buttons[@"Show battery status"] setState:NSControlStateValueOn];
        [format selectItemAtIndex:1];
        [sky selectItemAtIndex:4];
        [clockPosition selectItemAtIndex:2];
        [FindPopUp(sheet.contentView, @"Clock style") selectItemAtIndex:1];
        [FindPopUp(sheet.contentView, @"Clock color") selectItemAtIndex:1];
        [(NSButton *)buttons[@"Show seconds"] setState:NSControlStateValueOff];
        [(NSButton *)buttons[@"Show date"] setState:NSControlStateValueOn];
        [Snapshot(sheet.contentView) writeToFile:[output stringByAppendingPathComponent:@"options-preview.png"] atomically:YES];
        for (NSSlider *slider in sliders) slider.doubleValue = slider.maxValue;
        [(NSButton *)buttons[@"Done"] performClick:nil];
        Pump(0.2);

        NSWindow *reopened = saver.configureSheet;
        [host beginSheet:reopened completionHandler:nil];
        Pump(0.15);
        [sliders removeAllObjects];
        [buttons removeAllObjects];
        CollectControls(reopened.contentView, sliders, buttons);
        if ([(NSButton *)buttons[@"Show clock"] state] != NSControlStateValueOn ||
            [(NSButton *)buttons[@"Show battery status"] state] != NSControlStateValueOn ||
            FindPopUp(reopened.contentView, @"Clock format").indexOfSelectedItem != 1 ||
            FindPopUp(reopened.contentView, @"Color theme").indexOfSelectedItem != 2 ||
            FindPopUp(reopened.contentView, @"Dynamic Sky").indexOfSelectedItem != 4 ||
            FindPopUp(reopened.contentView, @"Clock position").indexOfSelectedItem != 2 ||
            FindPopUp(reopened.contentView, @"Clock style").indexOfSelectedItem != 1 ||
            FindPopUp(reopened.contentView, @"Clock color").indexOfSelectedItem != 1 ||
            [(NSButton *)buttons[@"Show seconds"] state] != NSControlStateValueOff ||
            [(NSButton *)buttons[@"Show date"] state] != NSControlStateValueOn) return 17;
        for (NSSlider *slider in sliders) if (fabs(slider.doubleValue - slider.maxValue) > 0.001) return 9;
        for (NSUInteger i = 0; i < sliders.count; i++) {
            [(NSSlider *)sliders[i] setDoubleValue:[originalValues[i] doubleValue]];
        }
        [(NSButton *)buttons[@"Show clock"] setState:originalClock];
        [(NSButton *)buttons[@"Show battery status"] setState:originalBattery];
        [FindPopUp(reopened.contentView, @"Clock format") selectItemAtIndex:originalFormat];
        [FindPopUp(reopened.contentView, @"Color theme") selectItemAtIndex:originalTheme];
        [FindPopUp(reopened.contentView, @"Dynamic Sky") selectItemAtIndex:originalSky];
        [FindPopUp(reopened.contentView, @"Clock position") selectItemAtIndex:originalPosition];
        [FindPopUp(reopened.contentView, @"Clock style") selectItemAtIndex:originalStyle];
        [FindPopUp(reopened.contentView, @"Clock color") selectItemAtIndex:originalColor];
        [(NSButton *)buttons[@"Show seconds"] setState:originalSeconds];
        [(NSButton *)buttons[@"Show date"] setState:originalDate];
        [(NSButton *)buttons[@"Done"] performClick:nil];
        Pump(0.15);

        [host orderOut:nil];
        ScreenSaverView *preview = [[principal alloc] initWithFrame:NSMakeRect(0, 0, 320, 200) isPreview:YES];
        NSWindow *previewHost = [[NSWindow alloc] initWithContentRect:preview.frame
                                                          styleMask:NSWindowStyleMaskBorderless
                                                            backing:NSBackingStoreBuffered defer:NO];
        previewHost.contentView = preview;
        [previewHost orderFront:nil];
        [preview startAnimation];
        Pump(0.15);
        NSData *small = Snapshot(preview);
        if (!small) return 10;
        Pump(0.25);
        if ([small isEqualToData:Snapshot(preview)]) return 11;
        [Snapshot(preview) writeToFile:[output stringByAppendingPathComponent:@"small-preview.png"] atomically:YES];
        [preview stopAnimation];
        [previewHost orderOut:nil];
        NSMutableArray<NSWindow *> *fullWindows = [NSMutableArray array];
        NSMutableArray<ScreenSaverView *> *fullSavers = [NSMutableArray array];
        for (NSScreen *screen in NSScreen.screens) {
            NSWindow *full = [[NSWindow alloc] initWithContentRect:screen.frame
                styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
            full.level = NSFloatingWindowLevel;
            full.ignoresMouseEvents = YES;
            ScreenSaverView *candidate = [[principal alloc] initWithFrame:NSMakeRect(0, 0, screen.frame.size.width, screen.frame.size.height) isPreview:NO];
            full.contentView = candidate;
            [fullWindows addObject:full];
            [fullSavers addObject:candidate];
            [full orderFront:nil];
            [candidate startAnimation];
        }
        Pump(0.25);
        NSMutableArray<NSData *> *fullFirst = [NSMutableArray array];
        for (ScreenSaverView *candidate in fullSavers) {
            NSData *snap = Snapshot(candidate);
            if (!snap) return 12;
            [fullFirst addObject:snap];
        }
        Pump(0.55);
        for (NSUInteger i = 0; i < fullSavers.count; i++) {
            ScreenSaverView *candidate = fullSavers[i];
            NSData *snap = Snapshot(candidate);
            if (!snap || [snap isEqualToData:fullFirst[i]]) return 13;
            [snap writeToFile:[output stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"display-%lu.png", (unsigned long)i + 1]] atomically:YES];
            [candidate stopAnimation];
            if (candidate.isAnimating) return 14;
            [fullWindows[i] orderOut:nil];
        }
        NSLog(@"PASS: bundle class, animation, stop, preferences, preview, and full-size views on %lu connected displays", (unsigned long)fullSavers.count);
    }
    return 0;
}
