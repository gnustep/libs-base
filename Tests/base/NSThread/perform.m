#import "ObjectTesting.h"
#import <Foundation/Foundation.h>

static NSRunLoopMode const CustomTestMode = @"CustomTestMode";

@interface PerformTestHelper : NSObject
{
@public
  NSThread        *executedOnThread;
  id               receivedArg;
  NSUInteger       callCount;
  NSConditionLock *doneLock;
  BOOL             shouldRaise;
}
- (void) recordExecution: (id)arg;
- (void) spawnAndWaitForMainThread;
- (void) workerThreadEntry: (NSConditionLock *)readyLock;
@end

@implementation PerformTestHelper

- (id) init
{
  self = [super init];
  if (self != nil)
    {
      doneLock = [[NSConditionLock alloc] initWithCondition: 0];
    }
  return self;
}

- (void) dealloc
{
  RELEASE(executedOnThread);
  RELEASE(receivedArg);
  RELEASE(doneLock);
  [super dealloc];
}

- (void) reset
{
  DESTROY(executedOnThread);
  DESTROY(receivedArg);
  callCount = 0;
  shouldRaise = NO;
  RELEASE(doneLock);
  doneLock = [[NSConditionLock alloc] initWithCondition: 0];
}

- (void) recordExecution: (id)arg
{
  if (shouldRaise)
    {
      [NSException raise: NSGenericException format: @"Test exception"];
    }
  ASSIGN(executedOnThread, [NSThread currentThread]);
  ASSIGN(receivedArg, arg);
  callCount++;

  [doneLock lock];
  [doneLock unlockWithCondition: 1];
}

- (void) spawnAndWaitForMainThread
{
  ENTER_POOL

  [self performSelectorOnMainThread: @selector(recordExecution:)
                         withObject: @"fromWorkerSync"
                      waitUntilDone: YES];
  LEAVE_POOL
}

- (void) workerThreadEntry: (NSConditionLock *)readyLock
{
  ENTER_POOL
  NSRunLoop         *rl = [NSRunLoop currentRunLoop];

  /* Ensure the run loop has an input source and signal readiness. */
  [readyLock lock];
  [readyLock unlockWithCondition: 1];

  while (![[NSThread currentThread] isCancelled])
    {
      ENTER_POOL
      [rl runMode: NSDefaultRunLoopMode
       beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      LEAVE_POOL
    }

  LEAVE_POOL
}

@end

int main()
{
  ENTER_POOL
  PerformTestHelper *helper = [PerformTestHelper new];
  NSConditionLock   *readyLock;
  NSThread          *worker;
  NSThread          *mainThread = [NSThread mainThread];
  BOOL               acquired;

  START_SET("NSThread performSelector methods")

  /* 1. Synchronous perform on current thread executes immediately inline */
  [helper reset];
  [helper performSelector: @selector(recordExecution:)
                 onThread: mainThread
               withObject: @"inlineArg"
            waitUntilDone: YES];
  PASS(helper->callCount == 1,
    "performSelector:onThread:withObject:waitUntilDone:YES"
    " on current thread runs immediately")
  PASS(helper->executedOnThread == mainThread,
    "inline perform ran on main thread")
  PASS_EQUAL(helper->receivedArg, @"inlineArg",
    "inline perform passed expected argument")

  /* 2. Asynchronous perform on main thread runs when run loop is spun */
  [helper reset];
  [helper performSelectorOnMainThread: @selector(recordExecution:)
                           withObject: @"asyncMainArg"
                        waitUntilDone: NO];
  PASS(helper->callCount == 0,
    "performSelectorOnMainThread:withObject:waitUntilDone:NO"
    " defers execution")

  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
    beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
  PASS(helper->callCount == 1,
    "deferred main-thread perform executes during run loop pass")
  PASS(helper->executedOnThread == mainThread,
    "deferred perform ran on main thread")
  PASS_EQUAL(helper->receivedArg, @"asyncMainArg",
    "deferred main-thread perform passed expected argument")

  /* 3. Mode filtering on main thread */
  [helper reset];
  [helper performSelectorOnMainThread: @selector(recordExecution:)
    withObject: @"customModeArg"
    waitUntilDone: NO
    modes: [NSArray arrayWithObject: CustomTestMode]];
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
    beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  PASS(helper->callCount == 0,
    "perform scheduled for custom mode does not fire in NSDefaultRunLoopMode");

  [[NSRunLoop currentRunLoop] runMode: CustomTestMode
    beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
  PASS(helper->callCount == 1
    && [helper->receivedArg isEqual: @"customModeArg"],
    "perform scheduled for custom mode fires when running in that mode")

  /* Empty modes array should be a no-op */
  [helper reset];
  [helper performSelectorOnMainThread: @selector(recordExecution:)
                           withObject: @"neverRuns"
                        waitUntilDone: YES
                                modes: [NSArray array]];
  PASS(helper->callCount == 0,
    "perform with empty modes array does not execute")

  /* 4. Start a dedicated worker thread with an active run loop */
  readyLock = [[NSConditionLock alloc] initWithCondition: 0];
  worker = [[NSThread alloc] initWithTarget: helper
                                   selector: @selector(workerThreadEntry:)
                                     object: readyLock];
  [worker start];
  acquired = [readyLock lockWhenCondition: 1
    beforeDate: [NSDate dateWithTimeIntervalSinceNow: 2.0]];
  if (acquired)
    {
      [readyLock unlock];
    }
  PASS(acquired, "worker thread started and entered run loop")

  /* 5. Asynchronous perform on worker thread */
  [helper reset];
  [helper performSelector: @selector(recordExecution:)
                 onThread: worker
               withObject: @"workerAsync"
            waitUntilDone: NO];
  acquired = [helper->doneLock lockWhenCondition: 1
    beforeDate: [NSDate dateWithTimeIntervalSinceNow: 2.0]];
  if (acquired)
    {
      [helper->doneLock unlock];
    }
  PASS(acquired && helper->callCount == 1,
    "performSelector:onThread:withObject:waitUntilDone:NO"
    " runs on worker thread")
  PASS(helper->executedOnThread == worker,
    "asynchronous perform executed on target worker thread")
  PASS_EQUAL(helper->receivedArg, @"workerAsync",
    "asynchronous worker perform passed expected argument")

  /* 6. Synchronous perform on worker thread */
  [helper reset];
  [helper performSelector: @selector(recordExecution:)
                 onThread: worker
               withObject: @"workerSync"
            waitUntilDone: YES];
  PASS(helper->callCount == 1,
    "performSelector:onThread:withObject:waitUntilDone:YES"
    " blocks until completion")
  PASS(helper->executedOnThread == worker,
    "synchronous perform executed on target worker thread")
  PASS_EQUAL(helper->receivedArg, @"workerSync",
    "synchronous worker perform passed expected argument")

  /* 7. Exception propagation across threads when waitUntilDone:YES */
  [helper reset];
  helper->shouldRaise = YES;
  PASS_EXCEPTION([helper performSelector: @selector(recordExecution:)
                                onThread: worker
                              withObject: nil
                           waitUntilDone: YES];,
    NSGenericException,
    "exception raised on worker thread propagates"
    " to caller when waitUntilDone:YES")

  /* 8. Synchronous perform from background thread onto main thread */
  [helper reset];
  [helper performSelectorInBackground: @selector(spawnAndWaitForMainThread)
                           withObject: nil];
  while ([helper->doneLock condition] == 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
	beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
  PASS(helper->callCount == 1 && helper->executedOnThread == mainThread,
    "performSelectorInBackground:withObject: and"
    " performSelectorOnMainThread:waitUntilDone:YES succeed")
  PASS_EQUAL(helper->receivedArg, @"fromWorkerSync",
    "worker-to-main synchronous perform passed expected argument")

  /* 9. Shut down worker thread and verify finished-thread exception */
  [worker cancel];
  while (![worker isFinished])
    {
      [NSThread sleepForTimeInterval: 0.02];
    }
  PASS([worker isFinished], "worker thread finished cleanly")

  PASS_EXCEPTION([helper performSelector: @selector(recordExecution:)
                                onThread: worker
                              withObject: nil
                           waitUntilDone: NO];,
    NSInternalInconsistencyException,
    "performing selector on a finished thread"
    " raises NSInternalInconsistencyException")

  RELEASE(worker);
  RELEASE(readyLock);
  RELEASE(helper);

  END_SET("NSThread performSelector methods")
  LEAVE_POOL
  return 0;
}
