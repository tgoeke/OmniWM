#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The private macOS classes and methods that `CVirtualDisplay` needs and that are missing.
/// Looks them up only. It creates nothing.
NSArray<NSString *> *CVirtualDisplayMissingParts(void);

/// A display that exists only in software. It lasts until `remove`, or until the program ends.
@interface CVirtualDisplay : NSObject

/// Nil if macOS refuses, or if a part is missing. One pixel is one point.
- (nullable instancetype)initWithName:(NSString *)name
                               vendor:(uint32_t)vendor
                              product:(uint32_t)product
                               serial:(uint32_t)serial
                                width:(uint32_t)width
                               height:(uint32_t)height
                          refreshRate:(double)refreshRate NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property(nonatomic, readonly) uint32_t displayID;

- (void)remove;

@end

NS_ASSUME_NONNULL_END
