#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs `body` and returns the Objective-C exception it threw, if any, so it never unwinds through Swift.
NSException *_Nullable ZigzagCatchingException(NS_NOESCAPE void (^body)(void)) NS_SWIFT_NAME(catchingException(_:));

/// Logs each Objective-C exception thrown on the main thread inside a Swift job, with where it was thrown. Caught
/// outside the job, one leaves the runtime pointing at the job's freed frame and a later main actor check crashes
/// there (#695), far from the throw; this names it. For debug builds.
void ZigzagLogThrowsInSwiftJobs(void) NS_SWIFT_NAME(logThrowsInSwiftJobs());

/// The name and reason of the last one it logged (tests).
NSString *_Nullable ZigzagLastThrowInSwiftJob(void) NS_SWIFT_NAME(lastThrowInSwiftJob());

NS_ASSUME_NONNULL_END
