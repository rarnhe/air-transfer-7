// Compiled into the existing helper. Only MobileSlideShow installs these hooks.
// Use UIKit declarations, but resolve classes at runtime so assetsd stays UIKit-free.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <substrate.h>
#include <notify.h>

static BOOL (*originalAction)(UIApplication *, SEL, SEL, id, id, UIEvent *);
static void (*originalEvent)(UIApplication *, SEL, UIEvent *);
static BOOL IsKind(id obj, NSString *name) {
    return obj && [obj isKindOfClass:NSClassFromString(name)];
}

static NSString *Normalized(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    return [[[text lowercaseString] componentsSeparatedByCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]] componentsJoinedByString:@""];
}

static BOOL SharedTitle(NSString *text) {
    return [@[@"共享",@"共享的照片流",@"共享照片流",@"共享的相簿",@"shared",@"sharing",@"sharedstreams"]
        containsObject:Normalized(text)];
}

static BOOL InSharedTab(UIView *view) {
    if (!view.window) return NO;
    for (UIResponder *node = view; node; node = node.nextResponder) {
        if (!IsKind(node, @"UIViewController")) continue;
        UIViewController *controller = (UIViewController *)node;
        UITabBarController *tabs = controller.tabBarController;
        UIViewController *selected = tabs.selectedViewController;
        if (!selected || tabs.presentedViewController || selected.presentedViewController) continue;
        if (![view isDescendantOfView:selected.view]) continue;
        UIViewController *top = IsKind(selected, @"UINavigationController") ?
            [(UINavigationController *)selected topViewController] : selected;
        if (top.presentedViewController) return NO;
        NSString *name = NSStringFromClass(top.class).lowercaseString;
        return SharedTitle(selected.tabBarItem.title) || SharedTitle(selected.title) ||
            SharedTitle(top.navigationItem.title) || SharedTitle(top.title) ||
            [name rangeOfString:@"sharedstream"].location != NSNotFound || [name rangeOfString:@"cloudshared"].location != NSNotFound;
    }
    return NO;
}

static BOOL NewStream(NSString *text) {
    return [@[@"创建新流",@"新建流",@"新建照片流",@"创建照片流",@"创建新照片流",@"建立新串流",
              @"createnewstream",@"newphotostream",@"createphotostream",@"newsharedstream",
              @"createnewphotostream",@"newstream",@"startsharing",@"开始共享"] containsObject:Normalized(text)];
}

static BOOL MatchesView(UIView *view, unsigned depth) {
    if (!view || view.hidden || !depth) return NO;
    if (NewStream(view.accessibilityLabel)) return YES;
    if (IsKind(view, @"UILabel") && NewStream([(UILabel *)view text])) return YES;
    if (IsKind(view, @"UIButton") && NewStream([(UIButton *)view currentTitle])) return YES;
    for (UIView *child in view.subviews)
        if (MatchesView(child, depth - 1)) return YES;
    return NO;
}

static BOOL RequestSwitch(void) {
    static NSTimeInterval last = -1;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now - last < 0.4) return YES;
    if (notify_post("com.local.airtransfer7.photos.request") != NOTIFY_STATUS_OK) return NO;
    last = now;
    return YES;
}

static BOOL StreamAction(UIApplication *app, SEL cmd, SEL action, id target, id sender, UIEvent *event) {
    UIView *view = IsKind(sender, @"UIView") ? sender : nil;
    if (!view && IsKind(sender, @"UIBarButtonItem") && IsKind(target, @"UIViewController"))
        view = [(UIViewController *)target view];
    if (view && (!event || event.type == UIEventTypeTouches) && InSharedTab(view)) {
        NSString *name = NSStringFromSelector(action).lowercaseString;
        BOOL create = [name hasPrefix:@"createnewstream"] || [name hasPrefix:@"createnewphotostream"] || [name hasPrefix:@"newphotostream"] ||
                      [name hasPrefix:@"createphotostream"] || [name hasPrefix:@"newsharedstream"];
        BOOL label = IsKind(sender, @"UIBarButtonItem") ? NewStream([(UIBarButtonItem *)sender title]) :
                     (IsKind(sender, @"UIControl") && MatchesView(view, 3));
        if ((create || label) && RequestSwitch()) return YES;
    }
    return originalAction(app, cmd, action, target, sender, event);
}

// Some iOS 7 builds implement the entry as a cell rather than a control.
static BOOL IsEntryTile(UIView *leaf) {
    for (UIView *v = leaf; v; v = v.superview) {
        if (IsKind(v, @"UIControl")) return NO; // handled by sendAction:
        if (IsKind(v, @"UITableViewCell") || IsKind(v, @"UICollectionViewCell"))
            return MatchesView(v, 6);
        if (IsKind(v, @"UIScrollView") || IsKind(v, @"UIWindow")) break;
    }
    // Custom placeholder tiles can use a label and a gesture recognizer.
    return (IsKind(leaf, @"UILabel") && NewStream([(UILabel *)leaf text])) ||
        (leaf.isAccessibilityElement && NewStream(leaf.accessibilityLabel));
}

static void StreamEvent(UIApplication *app, SEL cmd, UIEvent *event) {
    static __weak UITouch *tracked;
    static CGPoint start;
    static NSTimeInterval began;
    if (event.type != UIEventTypeTouches) {
        originalEvent(app, cmd, event);
        return;
    }
    UITouch *touch = event.allTouches.count == 1 ? event.allTouches.anyObject : nil;
    if (!touch) {
        tracked = nil;
    } else if (touch.phase == UITouchPhaseBegan) {
        tracked = touch;
        start = [touch locationInView:nil];
        began = touch.timestamp;
    } else if (touch == tracked) {
        CGPoint point = [touch locationInView:nil];
        if (fabs(point.x-start.x) > 10 || fabs(point.y-start.y) > 10 || touch.phase == UITouchPhaseCancelled)
            tracked = nil;
        if (tracked && touch.phase == UITouchPhaseEnded) {
            tracked = nil;
            if (touch.tapCount == 1 && touch.timestamp - began < 0.65 &&
                InSharedTab(touch.view) && IsEntryTile(touch.view) && RequestSwitch()) {
                // Suppress the original iCloud creation action for this single tap only.
                for (UIGestureRecognizer *gesture in touch.gestureRecognizers) {
                    if (gesture.enabled) {
                        gesture.enabled = NO;
                        gesture.enabled = YES;
                    }
                }
                [touch.view touchesCancelled:[NSSet setWithObject:touch] withEvent:event];
                return;
            }
        }
    }
    originalEvent(app, cmd, event);
}

void InstallSharedStreamEntry(void) {
    Class cls = NSClassFromString(@"UIApplication");
    if (cls && class_getInstanceMethod(cls, @selector(sendAction:to:from:forEvent:)))
        MSHookMessageEx(cls, @selector(sendAction:to:from:forEvent:), (IMP)StreamAction, (IMP *)&originalAction);
    if (cls && class_getInstanceMethod(cls, @selector(sendEvent:)))
        MSHookMessageEx(cls, @selector(sendEvent:), (IMP)StreamEvent, (IMP *)&originalEvent);
}
