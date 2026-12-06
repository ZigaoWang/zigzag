#import "ObjCExceptions.h"
#import <objc/objc-exception.h>

NSException *ZigzagCatchingException(NS_NOESCAPE void (^body)(void)) {
    @try {
        body();
    } @catch (NSException *exception) {
        return exception;
    }
    return nil;
}

static objc_exception_preprocessor ZigzagNextPreprocessor;
static NSString *ZigzagLastThrow;

NSString *ZigzagLastThrowInSwiftJob(void) { return ZigzagLastThrow; }

static id ZigzagLogThrowInSwiftJob(id thrown) {
    if ([NSThread isMainThread] && [thrown isKindOfClass:[NSException class]]) {
        NSArray<NSString *> *frames = [NSThread callStackSymbols];
        for (NSString *frame in frames) {
            // An async job's stack ends in its task's completeTask, not swift_job_run.
            if (![frame containsString:@"swift_job_run"] && ![frame containsString:@"completeTask"]) continue;
            NSException *exception = thrown;
            ZigzagLastThrow = [NSString stringWithFormat:@"%@: %@", exception.name, exception.reason];
            NSLog(@"Exception thrown inside a Swift job: %@: %@\n%@", exception.name, exception.reason,
                  [frames componentsJoinedByString:@"\n"]);
            break;
        }
    }
    return ZigzagNextPreprocessor ? ZigzagNextPreprocessor(thrown) : thrown;
}

void ZigzagLogThrowsInSwiftJobs(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ ZigzagNextPreprocessor = objc_setExceptionPreprocessor(ZigzagLogThrowInSwiftJob); });
}
