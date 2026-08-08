#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MWSharedStore : NSObject
+ (BOOL)writeState:(NSDictionary *)state error:(NSError *_Nullable *_Nullable)error;
+ (nullable NSDictionary *)readState;
+ (BOOL)writeTraffic:(NSDictionary *)traffic error:(NSError *_Nullable *_Nullable)error;
+ (nullable NSDictionary *)readTraffic;
+ (BOOL)queueIntent:(NSDictionary *)intent error:(NSError *_Nullable *_Nullable)error;
+ (nullable NSDictionary *)takeIntent;
@end

NS_ASSUME_NONNULL_END
