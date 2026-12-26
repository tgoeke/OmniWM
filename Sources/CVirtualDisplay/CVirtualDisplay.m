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
    self = [super init];
    if (!self || CVirtualDisplayMissingParts().count > 0) return nil;
    // Nothing may keep the display alive after `remove`.
    @autoreleasepool {
        @try {
            CGVirtualDisplayDescriptor *descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
            descriptor.name = name;
            descriptor.vendorID = vendor;
            descriptor.productID = product;
            descriptor.serialNum = serial;
            descriptor.maxPixelsWide = width;
            descriptor.maxPixelsHigh = height;
            // About 100 pixels per inch, so that macOS does not choose a doubled resolution.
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
            if (!descriptor || !mode || !settings) return nil;
            settings.hiDPI = 0;
            settings.modes = @[ mode ];

            _display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
            if (!_display || ![_display applySettings:settings] || _display.displayID == kCGNullDirectDisplay) {
                _display = nil;
                return nil;
            }
            _displayID = _display.displayID;
        } @catch (NSException *exception) {
            _display = nil;
            return nil;
        }
    }
    return self;
}

- (void)remove {
    @autoreleasepool {
        _display = nil;
    }
}

@end
