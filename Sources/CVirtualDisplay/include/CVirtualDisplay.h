#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One virtual display, made with CoreGraphics' private CGVirtualDisplay classes. It exists as long as this object does.
@interface OPVirtualDisplay : NSObject

@property (readonly) CGDirectDisplayID displayID;

/// The first private class or method that is missing or has changed on this macOS, or nil if all are as expected. Creates nothing.
+ (nullable NSString *)missingInterface;

/// Creates a 2x display of this many points. Returns nil if macOS refuses. Never retries.
+ (nullable instancetype)displayWithName:(NSString *)name
                                   width:(uint32_t)width
                                  height:(uint32_t)height
                                  vendor:(uint32_t)vendor
                                 product:(uint32_t)product
                                  serial:(uint32_t)serial;

/// Removes the display. macOS takes a moment to finish.
- (void)remove;

- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
