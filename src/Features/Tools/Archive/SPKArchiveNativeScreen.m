#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "SPKArchiveDownloadViewController.h"
#import "SPKStrings.h"

static const void *kSPKArchiveButtonAdded = &kSPKArchiveButtonAdded;

static BOOL SPKArchiveClassNameContains(UIViewController *controller, NSString *needle) {
    for (Class cls = controller.class; cls; cls = class_getSuperclass(cls)) {
        NSString *name = NSStringFromClass(cls);
        if ([name containsString:needle]) return YES;
    }
    return NO;
}

static BOOL SPKArchiveIsStoriesScreen(UIViewController *controller) {
    return SPKArchiveClassNameContains(controller, @"IGStoryArchiveViewController") ||
           SPKArchiveClassNameContains(controller, @"IGStoriesArchiveHomeViewController") ||
           SPKArchiveClassNameContains(controller, @"IGArchiveStoryCalendarViewController");
}

static BOOL SPKArchiveIsPostsScreen(UIViewController *controller) {
    if (SPKArchiveClassNameContains(controller, @"ArchiveFeed") ||
        SPKArchiveClassNameContains(controller, @"ArchivedFeed") ||
        SPKArchiveClassNameContains(controller, @"OnlyMeFeed"))
        return YES;
    NSString *title = controller.navigationItem.title ?: controller.title;
    return [title isEqualToString:@"Posts archive"];
}

static void SPKArchiveAttachButton(UIViewController *controller) {
    if (objc_getAssociatedObject(controller, kSPKArchiveButtonAdded)) return;
    BOOL stories = SPKArchiveIsStoriesScreen(controller);
    BOOL posts = !stories && SPKArchiveIsPostsScreen(controller);
    if (!stories && !posts) return;
    objc_setAssociatedObject(controller, kSPKArchiveButtonAdded, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithPrimaryAction:[UIAction actionWithTitle:SPKL(@"ARCHIVE_DOWNLOAD_TITLE")
                                                                             image:nil
                                                                        identifier:nil
                                                                           handler:^(__kindof UIAction *action) {
        (void)action;
        SPKArchiveDownloadViewController *download = [SPKArchiveDownloadViewController new];
        if (controller.navigationController) [controller.navigationController pushViewController:download animated:YES];
        else {
            UINavigationController *wrap = [[UINavigationController alloc] initWithRootViewController:download];
            [controller presentViewController:wrap animated:YES completion:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (stories) [download startStoriesDownload];
            else [download startPostsDownload];
        });
    }]];
    NSMutableArray *items = [controller.navigationItem.rightBarButtonItems mutableCopy] ?: [NSMutableArray array];
    [items addObject:item];
    controller.navigationItem.rightBarButtonItems = items;
}

static void (*SPKArchiveOrigViewDidAppear)(id, SEL, BOOL);

static void SPKArchiveViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (SPKArchiveOrigViewDidAppear) SPKArchiveOrigViewDidAppear(self, _cmd, animated);
    if ([self isKindOfClass:UIViewController.class]) SPKArchiveAttachButton(self);
}

void SPKInstallArchiveNativeScreenHooksIfNeeded(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Method method = class_getInstanceMethod(UIViewController.class, @selector(viewDidAppear:));
        SPKArchiveOrigViewDidAppear = (void *)method_getImplementation(method);
        method_setImplementation(method, (IMP)SPKArchiveViewDidAppear);
    });
}
