#import <UIKit/UIKit.h>

// Retain the installation bundle for upgrades. Opening it never changes the service.
@interface AirTransfer7AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AirTransfer7AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    UIViewController *page = [UIViewController new];
    UILabel *help = [[UILabel alloc] initWithFrame:CGRectInset(page.view.bounds, 28, 28)];
    help.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    help.numberOfLines = 0;
    help.textAlignment = NSTextAlignmentCenter;
    help.text = @"AirTransfer7\n\n照片 → 共享 → 创建新流\n点击一次开启传输，再点一次关闭。\n照片图标右上角显示监听端口。";
    page.view.backgroundColor = UIColor.whiteColor;
    [page.view addSubview:help];
    self.window.rootViewController = page;
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AirTransfer7AppDelegate.class)); }
}
