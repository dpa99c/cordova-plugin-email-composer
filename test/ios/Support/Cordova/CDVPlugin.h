#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, CDVCommandStatus) {
    CDVCommandStatus_OK = 0
};

@interface CDVInvokedUrlCommand : NSObject

@property (nonatomic, copy) NSArray* arguments;
@property (nonatomic, copy) NSString* callbackId;

- (instancetype)initWithArguments:(NSArray*)arguments callbackId:(NSString*)callbackId;
- (id)argumentAtIndex:(NSUInteger)index;

@end

@interface CDVPluginResult : NSObject

@property (nonatomic, assign) CDVCommandStatus status;
@property (nonatomic, strong) id message;

+ (instancetype)resultWithStatus:(CDVCommandStatus)status messageAsBool:(BOOL)value;
+ (instancetype)resultWithStatus:(CDVCommandStatus)status messageAsDictionary:(NSDictionary*)value;

@end

@protocol CDVCommandDelegate <NSObject>

- (void)sendPluginResult:(CDVPluginResult*)result callbackId:(NSString*)callbackId;
- (void)runInBackground:(void (^)(void))block;

@end

@interface CDVPlugin : NSObject

@property (nonatomic, strong) id<CDVCommandDelegate> commandDelegate;
@property (nonatomic, strong) UIViewController* viewController;

- (void)pluginInitialize;

@end
