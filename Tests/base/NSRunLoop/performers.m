/*
 * Combined NSRunLoop performer tests.
 *
 * Combines the GNUstep libs-base tests:
 *   Tests/base/NSRunLoop/performers.m
 *   Tests/base/NSRunLoop/nestedPerformers.m
 *
 * Adds coverage for performers queued by a running performer, ordering,
 * and NSRunLoopCommonModes.  This file is intended to be built in the
 * GNUstep libs-base test environment (Testing.h is supplied there).
 */

#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSString.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSFileHandle.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSTimer.h>

static NSString * const nestedMode = @"GSTestNestedMode";

@interface NestedRunner : NSObject
{
@public
  NSMutableString *log;
  NSString *cancelArgument;
}
- (void) outer: (id)ignored;
- (void) note: (NSString *)s;
- (void) tick: (NSTimer *)t;
@end

@implementation NestedRunner
- (id) init
{
  if ((self = [super init]) != nil)
    log = [NSMutableString new];
  return self;
}
- (void) dealloc
{
  [log release];
  [super dealloc];
}
- (void) outer: (id)ignored
{
  NSRunLoop *run = [NSRunLoop currentRunLoop];
  [log appendString: @"A("];
  if (cancelArgument != nil)
    [run cancelPerformSelector: @selector(note:)
                         target: self
                       argument: cancelArgument];
  [run runMode: nestedMode
    beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
  [log appendString: @")"];
}
- (void) note: (NSString *)s
{
  [log appendString: s];
}
- (void) tick: (NSTimer *)t
{
}
@end

/*
 * The first callback queues the second callback.  The counter/log let the
 * test distinguish the current run-loop pass from the following pass.
 */
@interface QueuingPerformer : NSObject
{
@public
  NSMutableString *log;
}
- (void) first: (id)arg;
- (void) second: (id)arg;
@end

@implementation QueuingPerformer
- (id)init
{
  if ((self = [super init]) != nil)
    log = [NSMutableString new];
  return self;
}
- (void)dealloc
{
  [log release];
  [super dealloc];
}
- (void)first: (id)arg
{
  [log appendString: @"first"];
  [[NSRunLoop currentRunLoop]
    performSelector: @selector(second:)
             target: self
           argument: nil
              order: 0
              modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
}
- (void)second: (id)arg
{
  [log appendString: @"second"];
}
@end

int main()
{
  START_SET("NSRunLoop performers")
  {
    NSRunLoop *run = [NSRunLoop currentRunLoop];
    NSDate *date;
    NSMutableString *str;
    NSFileHandle *fh = [NSFileHandle fileHandleWithStandardInput];
    NSTimeInterval delay = 0.1;

    /*
     * Keep a real input source available, as in the original performers
     * test.  Some test runners redirect stdin; the original skip is retained.
     */
    [fh retain];
    [fh readInBackgroundAndNotify];

    str = [[NSMutableString alloc] init];
    [run performSelector: @selector(appendString:)
                  target: str
                argument: @"foo"
                   order: 0
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    date = [NSDate dateWithTimeIntervalSinceNow: delay];
    [run runUntilDate: date];
    PASS([str isEqual: @"foo"],
      "-performSelector:target:argument:order:modes: works for one performer")
    DESTROY(str);

    str = [[NSMutableString alloc] init];
    [run performSelector: @selector(appendString:)
                  target: str
                argument: @"foo"
                   order: 0
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    date = [NSDate dateWithTimeIntervalSinceNow: delay];
    [run runUntilDate: date];
    [run runUntilDate: date];
    if ([str isEqual: @""])
      SKIP("it looks like stdin is redirected")
    PASS([str isEqual: @"foo"],
      "-performSelector:target:argument:order:modes: only sends the message once")
    DESTROY(str);

    str = [[NSMutableString alloc] init];
    [run performSelector: @selector(appendString:)
                  target: str argument: @"bar" order: 11
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    [run performSelector: @selector(appendString:)
                  target: str argument: @"foo" order: 10
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    date = [NSDate dateWithTimeIntervalSinceNow: delay];
    [run runUntilDate: date];
    PASS([str isEqual: @"foobar"],
      "-performSelector:target:argument:order:modes: orders performers correctly")
    DESTROY(str);

    str = [[NSMutableString alloc] init];
    [run performSelector: @selector(appendString:)
                  target: str argument: @"foo" order: 10
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    [run performSelector: @selector(appendString:)
                  target: str argument: @"bar" order: 11
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    [run performSelector: @selector(appendString:)
                  target: str argument: @"zot" order: 11
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    [run cancelPerformSelector: @selector(appendString:)
                        target: str argument: @"bar"];
    date = [NSDate dateWithTimeIntervalSinceNow: delay];
    [run runUntilDate: date];
    PASS([str isEqual: @"foozot"],
      "-cancelPerformSelector:target:argument: works")
    DESTROY(str);

    str = [[NSMutableString alloc] init];
    [run performSelector: @selector(appendString:)
                  target: str argument: @"foo" order: 10
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    [run performSelector: @selector(appendString:)
                  target: str argument: @"zot" order: 11
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
    [run cancelPerformSelectorsWithTarget: str];
    date = [NSDate dateWithTimeIntervalSinceNow: delay];
    [run runUntilDate: date];
    PASS([str isEqualToString: @""],
      "-cancelPerformSelectorsWithTarget: works")
    DESTROY(str);

    [fh closeFile];
    [fh release];
  }
  END_SET("NSRunLoop performers")

  START_SET("NSRunLoop performers and nested run loops")
  {
    NSRunLoop *run = [NSRunLoop currentRunLoop];
    NSArray *defaultOnly = [NSArray arrayWithObject: NSDefaultRunLoopMode];
    NSArray *both = [NSArray arrayWithObjects:
                      NSDefaultRunLoopMode, nestedMode, nil];
    NSTimer *keepAlive;
    NestedRunner *r;

    /* Keep both modes runnable during nested run-loop passes. */
    keepAlive = [NSTimer timerWithTimeInterval: 1000.0
                                        target: AUTORELEASE([NestedRunner new])
                                      selector: @selector(tick:)
                                      userInfo: nil
                                       repeats: YES];
    [run addTimer: keepAlive forMode: NSDefaultRunLoopMode];
    [run addTimer: keepAlive forMode: nestedMode];

    r = [NestedRunner new];
    [run performSelector: @selector(outer:) target: r argument: nil
                   order: 0 modes: defaultOnly];
    [run performSelector: @selector(note:) target: r argument: @"B"
                   order: 10 modes: both];
    [run runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
    PASS_EQUAL(r->log, @"A(B)",
      "a nested run loop fires a performer queued behind the running one"
      " in a mode the nested loop runs, and it fires only once")
    RELEASE(r);

    r = [NestedRunner new];
    [run performSelector: @selector(outer:) target: r argument: nil
                   order: 0 modes: defaultOnly];
    [run performSelector: @selector(note:) target: r argument: @"C"
                   order: 10 modes: defaultOnly];
    [run runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
    PASS_EQUAL(r->log, @"A()C",
      "a performer not scheduled in the nested mode waits for the outer pass")
    RELEASE(r);

    r = [NestedRunner new];
    r->cancelArgument = @"D";
    [run performSelector: @selector(outer:) target: r argument: nil
                   order: 0 modes: defaultOnly];
    [run performSelector: @selector(note:) target: r argument: @"D"
                   order: 10 modes: defaultOnly];
    [run runMode: NSDefaultRunLoopMode
      beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
    PASS_EQUAL(r->log, @"A()",
      "a performer cancelled by an earlier performer of the same pass"
      " does not fire")
    RELEASE(r);

    [keepAlive invalidate];
  }
  END_SET("NSRunLoop performers and nested run loops")

  START_SET("NSRunLoop performer scheduling semantics")
  {
    NSRunLoop *run = [NSRunLoop currentRunLoop];
    QueuingPerformer *q = [QueuingPerformer new];
    NSDate *deadline;

    [run performSelector: @selector(first:) target: q argument: nil
                   order: 0
                   modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];

    /*
     * runMode:beforeDate: performs one run-loop pass.  The first callback
     * queues "second" while that pass is in progress; it must remain queued
     * until a subsequent pass.
     */
    deadline = [NSDate dateWithTimeIntervalSinceNow: 0.05];
    [run runMode: NSDefaultRunLoopMode beforeDate: deadline];
testHopeful = YES;
    PASS([q->log isEqualToString: @"first"],
      "a performer queued by a performer does not run in the same pass")
testHopeful = NO;

    deadline = [NSDate dateWithTimeIntervalSinceNow: 0.05];
    [run runMode: NSDefaultRunLoopMode beforeDate: deadline];
    PASS([q->log isEqualToString: @"firstsecond"],
      "a performer queued by a performer runs on the next pass")
    RELEASE(q);
  }
  END_SET("NSRunLoop performer scheduling semantics")

  START_SET("NSRunLoop common-mode performers")

  NSRunLoop		*run = [NSRunLoop currentRunLoop];
  NSMutableString	*log = [NSMutableString new];
  NSDate		*deadline;

  /*
   * Schedule one callback for the concrete mode and one for the common
   * modes pseudo-mode, then execute the concrete default mode.  The common
   * modes performer should be eligible in that mode as well.
   */
  [run performSelector: @selector(appendString:)
		target: log argument: @"specific" order: 10
		 modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
  [run performSelector: @selector(appendString:)
		target: log argument: @"common" order: 20
		 modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];

  deadline = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  [run runMode: NSDefaultRunLoopMode beforeDate: deadline];

  PASS([log isEqualToString: @"specificcommon"],
    "a common-modes performer and a specific-mode performer both fire"
    " when running that specific mode")

  /* Common-mode performer has the lower order, despite being
   * registered after the default-mode performer. */
  [log setString: @""];
  [run performSelector: @selector(appendString:)
		target: log argument: @"B" order: 20
		 modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
  [run performSelector: @selector(appendString:)
		target: log argument: @"A" order: 10
		 modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
  deadline = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  [run runMode: NSDefaultRunLoopMode beforeDate: deadline];
  PASS([log isEqualToString: @"AB"],
    "common-mode performer with lower order executes first")

  /* Default-mode performer has the lower order, despite being
   * registered after the common-mode performer. */
  [log setString: @""];
  [run performSelector: @selector(appendString:)
		target: log argument: @"B" order: 20
		 modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
  [run performSelector: @selector(appendString:)
		target: log argument: @"A" order: 10
		 modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
  deadline = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  [run runMode: NSDefaultRunLoopMode beforeDate: deadline];
  PASS([log isEqualToString: @"AB"],
    "default-mode performer with lower order executes first")

  /* Three performers registered in reverse execution order,
   * with the middle performer scheduled in common modes. */
  [log setString: @""];
  [run performSelector: @selector(appendString:)
		target: log argument: @"C" order: 30
		 modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
  [run performSelector: @selector(appendString:)
		target: log argument: @"B" order: 20
		 modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
  [run performSelector: @selector(appendString:)
		target: log argument: @"A" order: 10
		 modes: [NSArray arrayWithObject: NSDefaultRunLoopMode]];
  deadline = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  [run runMode: NSDefaultRunLoopMode beforeDate: deadline];
  PASS([log isEqualToString: @"ABC"],
    "three performers are ordered across default and common modes")
  DESTROY(log);

  END_SET("NSRunLoop common-mode performers")

  return 0;
}
