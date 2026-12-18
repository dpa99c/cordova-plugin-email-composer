#import <UIKit/UIKit.h>

@interface EmailComposerTestHostDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow* window;
@end

@interface EmailComposerTestSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow* window;
@end

@implementation EmailComposerTestSceneDelegate

- (void)scene:(UIScene*)scene willConnectToSession:(UISceneSession*)session options:(UISceneConnectionOptions*)connectionOptions
{
    if (![scene isKindOfClass:[UIWindowScene class]]) return;

    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene*)scene];
    self.window.rootViewController = [[UIViewController alloc] init];
    [self.window makeKeyAndVisible];
}

@end

@implementation EmailComposerTestHostDelegate

- (UISceneConfiguration*)application:(UIApplication*)application
    configurationForConnectingSceneSession:(UISceneSession*)session
                                    options:(UISceneConnectionOptions*)options
{
    UISceneConfiguration* configuration = [[UISceneConfiguration alloc]
        initWithName:@"Email Composer Tests" sessionRole:session.role];
    configuration.delegateClass = EmailComposerTestSceneDelegate.class;
    return configuration;
}

@end

int main(int argc, char* argv[])
{
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(EmailComposerTestHostDelegate.class));
    }
}
