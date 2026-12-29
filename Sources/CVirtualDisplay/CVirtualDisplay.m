#import "CVirtualDisplay.h"

#import <CoreGraphics/CoreGraphics.h>

// Private classes in CoreGraphics. They are only described here and are found by name when the
// program runs, so that it still starts on a macOS version without them.
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic, retain) NSArray *modes;
@property(nonatomic) uint32_t hiDPI;
@end

@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic, retain) NSString *name;
@property(nonatomic) uint32_t vendorID;
@property(nonatomic) uint32_t productID;
@property(nonatomic) uint32_t serialNum;
@property(nonatomic) uint32_t maxPixelsWide;
@property(nonatomic) uint32_t maxPixelsHigh;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) CGPoint redPrimary;
@property(nonatomic) CGPoint greenPrimary;
@property(nonatomic) CGPoint bluePrimary;
@property(nonatomic) CGPoint whitePoint;
@property(nonatomic, retain) dispatch_queue_t queue;
@end

@interface CGVirtualDisplay : NSObject
@property(nonatomic, readonly) uint32_t displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

NSArray<NSString *> *CVirtualDisplayMissingParts(void) {
    NSDictionary<NSString *, NSArray<NSString *> *> *needed = @{
        @"CGVirtualDisplay" : @[ @"initWithDescriptor:", @"applySettings:", @"displayID" ],
        @"CGVirtualDisplayDescriptor" : @[
            @"setName:", @"setVendorID:", @"setProductID:", @"setSerialNum:", @"setMaxPixelsWide:",
            @"setMaxPixelsHigh:", @"setSizeInMillimeters:", @"setRedPrimary:", @"setGreenPrimary:",
            @"setBluePrimary:", @"setWhitePoint:", @"setQueue:"
        ],
        @"CGVirtualDisplaySettings" : @[ @"setModes:", @"setHiDPI:" ],
        @"CGVirtualDisplayMode" : @[ @"initWithWidth:height:refreshRate:" ],
    };
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (NSString *name in [needed.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        Class found = NSClassFromString(name);
        if (!found) {
            [missing addObject:name];
            continue;
        }
        for (NSString *method in needed[name]) {
            if (![found instancesRespondToSelector:NSSelectorFromString(method)]) {
                [missing addObject:[NSString stringWithFormat:@"%@ %@", name, method]];
            }
        }
    }
    return missing;
}

@implementation CVirtualDisplay {
    CGVirtualDisplay *_display;
}

- (instancetype)initWithName:(NSString *)name
                      vendor:(uint32_t)vendor
                     product:(uint32_t)product
                      serial:(uint32_t)serial
                       width:(uint32_t)width
                      height:(uint32_t)height
                 refreshRate:(double)refreshRate {
    return [self initWithName:name vendor:vendor product:product serial:serial width:width height:height scale:1
                  refreshRate:refreshRate problem:nil];
}

- (instancetype)initWithName:(NSString *)name
                      vendor:(uint32_t)vendor
                     product:(uint32_t)product
                      serial:(uint32_t)serial
                       width:(uint32_t)width
                      height:(uint32_t)height
                       scale:(uint32_t)scale
                 refreshRate:(double)refreshRate
                     problem:(NSString **)problem {
    self = [super init];
    // Kept outside the pool, which would release a text that was made inside it.
    NSString *reason = nil;
    if (!self) return nil;
    NSArray<NSString *> *missing = CVirtualDisplayMissingParts();
    if (missing.count > 0) {
        if (problem) *problem = [@"macOS lacks " stringByAppendingString:[missing componentsJoinedByString:@", "]];
        return nil;
    }
    // Nothing may keep the display alive after `remove`.
    @autoreleasepool {
        @try {
            CGVirtualDisplayDescriptor *descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
            descriptor.name = name;
            descriptor.vendorID = vendor;
            descriptor.productID = product;
            descriptor.serialNum = serial;
            descriptor.maxPixelsWide = width * scale;
            descriptor.maxPixelsHigh = height * scale;
            // About 100 points per inch, so that macOS does not choose another scale.
            descriptor.sizeInMillimeters = CGSizeMake(width * 0.25, height * 0.25);
            // The colors of sRGB.
            descriptor.redPrimary = CGPointMake(0.64, 0.33);
            descriptor.greenPrimary = CGPointMake(0.30, 0.60);
            descriptor.bluePrimary = CGPointMake(0.15, 0.06);
            descriptor.whitePoint = CGPointMake(0.3127, 0.3290);
            descriptor.queue = dispatch_queue_create("works.summitcode.omnispacewm.ospark.parking-display", DISPATCH_QUEUE_SERIAL);

            CGVirtualDisplayMode *mode = [[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:width
                                                                                                    height:height
                                                                                               refreshRate:refreshRate];
            CGVirtualDisplaySettings *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
            // Then the size of a mode is in points.
            settings.hiDPI = scale > 1;
            if (descriptor && mode && settings) {
                settings.modes = @[ mode ];
                _display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
                if (!_display) {
                    reason = @"macOS made no display from the description";
                } else if (![_display applySettings:settings]) {
                    reason = @"macOS refused the resolution";
                } else if (_display.displayID == kCGNullDirectDisplay) {
                    reason = @"macOS gave the display no number";
                } else {
                    _displayID = _display.displayID;
                }
            } else {
                reason = @"macOS made no description, mode or settings for a display";
            }
        } @catch (NSException *exception) {
            reason = [NSString stringWithFormat:@"macOS reported %@: %@", exception.name, exception.reason];
        }
        if (reason) _display = nil;
    }
    if (reason) {
        if (problem) *problem = reason;
        return nil;
    }
    return self;
}

- (void)remove {
    @autoreleasepool {
        _display = nil;
    }
}

@end
