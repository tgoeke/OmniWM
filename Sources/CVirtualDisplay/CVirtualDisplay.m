#import "CVirtualDisplay.h"
#import <objc/runtime.h>

// Protocols describe the private methods without linking against the private classes, which are looked up by name.
@protocol OPDescriptor <NSObject>
- (void)setQueue:(dispatch_queue_t)queue;
- (void)setName:(NSString *)name;
- (void)setMaxPixelsWide:(unsigned int)value;
- (void)setMaxPixelsHigh:(unsigned int)value;
- (void)setSizeInMillimeters:(CGSize)value;
- (void)setVendorID:(unsigned int)value;
- (void)setProductID:(unsigned int)value;
- (void)setSerialNum:(unsigned int)value;
- (void)setRedPrimary:(CGPoint)value;
- (void)setGreenPrimary:(CGPoint)value;
- (void)setBluePrimary:(CGPoint)value;
- (void)setWhitePoint:(CGPoint)value;
@end

@protocol OPMode <NSObject>
- (nullable id)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
@end

@protocol OPSettings <NSObject>
- (void)setHiDPI:(unsigned int)value;
- (void)setModes:(NSArray *)modes;
@end

@protocol OPDisplay <NSObject>
- (nullable id)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
- (unsigned int)displayID;
@end

static NSString *const kDescriptor = @"CGVirtualDisplayDescriptor";
static NSString *const kMode = @"CGVirtualDisplayMode";
static NSString *const kSettings = @"CGVirtualDisplaySettings";
static NSString *const kDisplay = @"CGVirtualDisplay";

@implementation OPVirtualDisplay {
    id<OPDisplay> _display;
}

+ (nullable NSString *)missingInterface {
    // Class, method, and the argument types read from macOS 27.3.1. Calling a method whose types changed would crash.
    NSArray<NSArray<NSString *> *> *required = @[
        @[kDescriptor, @"setQueue:", @"v24@0:8@16"],
        @[kDescriptor, @"setName:", @"v24@0:8@16"],
        @[kDescriptor, @"setMaxPixelsWide:", @"v20@0:8I16"],
        @[kDescriptor, @"setMaxPixelsHigh:", @"v20@0:8I16"],
        @[kDescriptor, @"setSizeInMillimeters:", @"v32@0:8{CGSize=dd}16"],
        @[kDescriptor, @"setVendorID:", @"v20@0:8I16"],
        @[kDescriptor, @"setProductID:", @"v20@0:8I16"],
        @[kDescriptor, @"setSerialNum:", @"v20@0:8I16"],
        @[kDescriptor, @"setRedPrimary:", @"v32@0:8{CGPoint=dd}16"],
        @[kDescriptor, @"setGreenPrimary:", @"v32@0:8{CGPoint=dd}16"],
        @[kDescriptor, @"setBluePrimary:", @"v32@0:8{CGPoint=dd}16"],
        @[kDescriptor, @"setWhitePoint:", @"v32@0:8{CGPoint=dd}16"],
        @[kMode, @"initWithWidth:height:refreshRate:", @"@32@0:8I16I20d24"],
        @[kSettings, @"setHiDPI:", @"v20@0:8I16"],
        @[kSettings, @"setModes:", @"v24@0:8@16"],
        @[kDisplay, @"initWithDescriptor:", @"@24@0:8@16"],
        @[kDisplay, @"applySettings:", @"B24@0:8@16"],
        @[kDisplay, @"displayID", @"I16@0:8"],
    ];
    for (NSArray<NSString *> *entry in required) {
        Class cls = NSClassFromString(entry[0]);
        if (!cls) return entry[0];
        Method method = class_getInstanceMethod(cls, NSSelectorFromString(entry[1]));
        const char *types = method ? method_getTypeEncoding(method) : NULL;
        if (!types || ![entry[2] isEqualToString:@(types)]) return [NSString stringWithFormat:@"%@ %@", entry[0], entry[1]];
    }
    return nil;
}

+ (nullable instancetype)displayWithName:(NSString *)name
                                   width:(uint32_t)width
                                  height:(uint32_t)height
                                  vendor:(uint32_t)vendor
                                 product:(uint32_t)product
                                  serial:(uint32_t)serial {
    if (width == 0 || height == 0 || vendor == 0 || product == 0 || serial == 0 || [self missingInterface]) return nil;
    @autoreleasepool {
        @try {
            id<OPDescriptor> descriptor = [[NSClassFromString(kDescriptor) alloc] init];
            [descriptor setQueue:dispatch_get_main_queue()];
            [descriptor setName:name];
            // The mode is in points. Twice as many pixels makes it a 2x display.
            [descriptor setMaxPixelsWide:width * 2];
            [descriptor setMaxPixelsHigh:height * 2];
            [descriptor setSizeInMillimeters:CGSizeMake(width * 25.4 / 110, height * 25.4 / 110)];
            [descriptor setVendorID:vendor];
            [descriptor setProductID:product];
            [descriptor setSerialNum:serial];
            // sRGB
            [descriptor setRedPrimary:CGPointMake(0.64, 0.33)];
            [descriptor setGreenPrimary:CGPointMake(0.30, 0.60)];
            [descriptor setBluePrimary:CGPointMake(0.15, 0.06)];
            [descriptor setWhitePoint:CGPointMake(0.3127, 0.3290)];

            id mode = [(id<OPMode>)[NSClassFromString(kMode) alloc] initWithWidth:width height:height refreshRate:60];
            id<OPSettings> settings = [[NSClassFromString(kSettings) alloc] init];
            if (!descriptor || !mode || !settings) return nil;
            [settings setHiDPI:1];
            [settings setModes:@[mode]];

            id<OPDisplay> display = [(id<OPDisplay>)[NSClassFromString(kDisplay) alloc] initWithDescriptor:descriptor];
            if (!display || ![display applySettings:settings] || [display displayID] == 0) return nil;
            OPVirtualDisplay *result = [[self alloc] initPrivate];
            result->_display = display;
            result->_displayID = [display displayID];
            return result;
        } @catch (NSException *exception) {
            return nil;
        }
    }
}

- (instancetype)initPrivate { return [super init]; }

- (void)remove {
    @autoreleasepool { _display = nil; }
}

@end
