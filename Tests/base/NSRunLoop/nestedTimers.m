
#import "ObjectTesting.h"

#import <Foundation/Foundation.h>

#if	defined(__APPLE__)
#import <CoreFoundation/CoreFoundation.h>
#endif

#include <math.h>

static NSString *
TS(NSDate *d)
{
  return [[NSCalendarDate dateWithTimeIntervalSinceReferenceDate:
    [d timeIntervalSinceReferenceDate]]
      descriptionWithCalendarFormat: @"%Y-%m-%d %H:%M:%S.%F"];
}

static NSString * const TestCommonMode = @"TimerNestedCommonMode";
static NSString * const TestNestedMode = @"TimerNestedNewMode";

static const NSTimeInterval TimerInterval = 0.5;
static const NSTimeInterval NestedDuration = 1.2;
static const NSTimeInterval TestTimeout = 5.0;

@interface TimerTarget : NSObject
{
@public
  BOOL	finished;
}
@end
@implementation TimerTarget
@end

@interface NestedTimerTarget : TimerTarget
{
@public
  unsigned count;
  unsigned nestedCallbacks;
  unsigned outerCallbacks;
  BOOL insideFirstCallback;
  BOOL firstCallbackReturned;
  NSString *modeToAdd;
  NSString *nestedMode;
}
- (void) fired: (NSTimer*)timer;
@end

@implementation NestedTimerTarget

- (void) fired: (NSTimer*)timer
{
  NSDate *now;
  NSDate *fireDate;

  count++;

  if (insideFirstCallback)
    nestedCallbacks++;
  else if (firstCallbackReturned)
    outerCallbacks++;

  NSLog(@"Callback %u ENTER", count);

  now = [NSDate date];
  fireDate = [timer fireDate];

  NSLog(@"  Current time: %@", TS(now));
  NSLog(@"  Timer fireDate: %@", TS(fireDate));
  NSLog(@"  Difference: %.6f",
    [fireDate timeIntervalSinceDate: now]);

  if (count == 1)
    {
      NSDate *endDate;

      insideFirstCallback = YES;

      NSLog(@"  Adding timer in mode %@", modeToAdd);

      [[NSRunLoop currentRunLoop]
        addTimer: timer
        forMode: modeToAdd];

      NSLog(@"  Entering nested run loop in %@ for %.1f seconds",
        nestedMode, NestedDuration);

      endDate = [NSDate dateWithTimeIntervalSinceNow: NestedDuration];

      while ([endDate timeIntervalSinceNow] > 0.0)
        {
          [[NSRunLoop currentRunLoop]
            runMode: nestedMode
            beforeDate: endDate];
        }

      NSLog(@"  Nested run loop returned");
      NSLog(@"  Callbacks during nested loop: %u", nestedCallbacks);

      insideFirstCallback = NO;
      firstCallbackReturned = YES;

      now = [NSDate date];
      fireDate = [timer fireDate];

      NSLog(@"  After nested loop:");
      NSLog(@"  Current time: %@", TS(now));
      NSLog(@"  Timer fireDate: %@", TS(fireDate));
      NSLog(@"  Difference: %.6f",
        [fireDate timeIntervalSinceDate: now]);
    }
  else if (firstCallbackReturned)
    {
      NSLog(@"  Timer fired again in the outer loop");
    }
  else
    {
      NSLog(@"  Timer fired recursively in the nested loop");
    }

  NSLog(@"Callback %u EXIT", count);

  if (outerCallbacks > 0)
    {
      [timer invalidate];
      finished = YES;
    }
}

@end


static const NSTimeInterval CadenceInterval = 0.8;
static const NSTimeInterval CadenceNestedDuration = 1.3;

@interface CadenceTimerTarget : TimerTarget
{
@public
  unsigned count;
  NSDate *firstScheduledDate;
  NSDate *firstCallbackStart;
  NSDate *firstCallbackEnd;
  NSDate *secondScheduledDate;
  NSDate *secondCallbackStart;
}
- (void) fired: (NSTimer*)timer;
@end

@implementation CadenceTimerTarget

- (void) fired: (NSTimer*)timer
{
  NSDate *now = [NSDate date];

  count++;

  NSLog(@"Cadence callback %u ENTER", count);
  NSLog(@"  Current time: %@", TS(now));
  NSLog(@"  Timer fireDate: %@", TS([timer fireDate]));

  if (count == 1)
    {
      NSDate *endDate;

      firstCallbackStart = RETAIN(now);
      firstScheduledDate = RETAIN([timer fireDate]);

      NSLog(@"  Entering nested default-mode run loop for %.1f seconds",
        CadenceNestedDuration);

      endDate = [NSDate dateWithTimeIntervalSinceNow:
        CadenceNestedDuration];

      while ([endDate timeIntervalSinceNow] > 0.0)
        {
          [[NSRunLoop currentRunLoop]
            runMode: NSDefaultRunLoopMode
            beforeDate: endDate];
        }

      firstCallbackEnd = RETAIN([NSDate date]);

      NSLog(@"  Nested run loop returned");
      NSLog(@"  First callback completing at: %@", TS(firstCallbackEnd));
    }
  else if (count == 2)
    {
      secondCallbackStart = RETAIN(now);
      secondScheduledDate = RETAIN([timer fireDate]);

      NSLog(@"  Second callback after first callback returned");
      NSLog(@"  Second callback time: %@", TS(secondCallbackStart));
      NSLog(@"  Second scheduled fire date: %@", TS(secondScheduledDate));

      [timer invalidate];
      finished = YES;
    }
  else
    {
      NSLog(@"  UNEXPECTED additional callback");
    }

  NSLog(@"Cadence callback %u EXIT", count);
}

- (void) dealloc
{
  RELEASE(firstScheduledDate);
  RELEASE(firstCallbackStart);
  RELEASE(firstCallbackEnd);
  RELEASE(secondScheduledDate);
  RELEASE(secondCallbackStart);
  [super dealloc];
}

@end


static NSTimer *
makeTimer(NestedTimerTarget *target)
{
  NSDate *date = [NSDate dateWithTimeIntervalSinceNow: TimerInterval];

  return AUTORELEASE([[NSTimer alloc]
    initWithFireDate: date
    interval: TimerInterval
    target: target
    selector: @selector(fired:)
    userInfo: nil
    repeats: YES]);
}


static void
runUntilFinished(NSRunLoop *loop, NSString *mode,
  TimerTarget *target, NSTimeInterval timeout)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while (!target->finished && [limit timeIntervalSinceNow] > 0.0)
    {
      [loop runMode: mode beforeDate: limit];
    }
}


static void
testCommonModes(NSRunLoop *loop)
{
  NestedTimerTarget *target;
  NSTimer *timer;

  START_SET("Common-mode timer with nested default-mode run loop")

  target = AUTORELEASE([NestedTimerTarget new]);

  target->modeToAdd = NSRunLoopCommonModes;
  target->nestedMode = NSDefaultRunLoopMode;

  timer = makeTimer(target);

  [loop addTimer: timer forMode: NSRunLoopCommonModes];

  NSLog(@"Starting test A: outer mode %@", TestCommonMode);

  runUntilFinished(loop, TestCommonMode, target, TestTimeout);

  PASS(target->finished,
    "timer fires again in outer common mode after callback returns")

  PASS(target->nestedCallbacks == 0,
    "common-mode timer does not fire in nested default mode")

  PASS(target->outerCallbacks >= 1,
    "timer resumes firing after first callback returns")

  [timer invalidate];

  END_SET("Common-mode timer with nested default-mode run loop")
}


static void
testNewMode(NSRunLoop *loop)
{
  NestedTimerTarget *target;
  NSTimer *timer;

  START_SET("Timer explicitly added to new mode during callback")

  target = AUTORELEASE([NestedTimerTarget new]);

  target->modeToAdd = TestNestedMode;
  target->nestedMode = TestNestedMode;

  timer = makeTimer(target);

  /* Initially register only in the outer custom mode. */
  [loop addTimer: timer forMode: TestCommonMode];

  NSLog(@"Starting test B: outer mode %@", TestCommonMode);

  runUntilFinished(loop, TestCommonMode, target, TestTimeout);

  PASS(target->finished,
    "timer fires again in outer mode after nested-mode callback")

testHopeful = YES;
  PASS(target->nestedCallbacks == 0,
    "timer added to new mode does not fire inside nested run loop")
testHopeful = NO;

  PASS(target->outerCallbacks >= 1,
    "timer continues firing in outer mode after nested loop")

  [timer invalidate];

  END_SET("Timer explicitly added to new mode during callback")
}


static void
testRepeatingTimerCadence(NSRunLoop *loop)
{
  CadenceTimerTarget *target;
  NSTimer *timer;
  NSDate *expectedDate;
  NSTimeInterval difference;
  NSTimeInterval returnDelay;

  START_SET("NSTimer repeating timer cadence after long callback")

  target = AUTORELEASE([CadenceTimerTarget new]);

  timer = AUTORELEASE([[NSTimer alloc]
    initWithFireDate:
      [NSDate dateWithTimeIntervalSinceNow: 0.5]
    interval: CadenceInterval
    target: target
    selector: @selector(fired:)
    userInfo: nil
    repeats: YES]);

NSLog(@"Fire at %@", TS([timer fireDate]));
  /* Register only in the outer custom mode.
     The nested default-mode loop cannot dispatch this timer.
   */
  [loop addTimer: timer forMode: TestCommonMode];

  NSLog(@"Starting cadence test: interval %.1f seconds",
    CadenceInterval);

  runUntilFinished(loop, TestCommonMode, target, 5.0);

  PASS(target->count == 2,
    "one subsequent callback after long first callback")

  PASS(target->finished,
    "second callback successfully terminates test")

  PASS(target->firstScheduledDate != nil
    && target->secondScheduledDate != nil, "target dates were set")
  if (testPassed)
    {
      /* The first missed firing is at F0 + interval.
         The next firing should be at F0 + 2 * interval.
       */
      expectedDate = [target->firstScheduledDate
        dateByAddingTimeInterval: 2.0 * CadenceInterval];

      difference = [target->secondScheduledDate
        timeIntervalSinceDate: expectedDate];

      NSLog(@"  Expected second scheduled date: %@", TS(expectedDate));
      NSLog(@"  Actual second scheduled date: %@",
	TS(target->secondScheduledDate));
      NSLog(@"  Scheduling difference: %.6f", difference);

testHopeful = YES;
      PASS(fabs(difference) < 0.2,
        "next fire date follows original scheduled cadence")
testHopeful = NO;
    }

  PASS (target->firstCallbackEnd != nil
    && target->secondCallbackStart != nil, "target dates were set")
  if (testPassed)
    {
      returnDelay = [target->secondCallbackStart
        timeIntervalSinceDate: target->firstCallbackEnd];

      NSLog(@"  Delay between callback completion and next callback: %.6f",
        returnDelay);

      PASS(returnDelay > 0.0 && returnDelay < 0.65,
        "next callback occurs at next scheduled interval, not after a full new interval")
    }

  [timer invalidate];

  END_SET("NSTimer repeating timer cadence after long callback")
}

int
main(void)
{
  ENTER_POOL

  NSRunLoop *loop = [NSRunLoop currentRunLoop];

#if	defined(__APPLE__)
  /* Register the outer custom mode as a common mode.
     This is the only Core Foundation operation. */
  CFRunLoopAddCommonMode(
    [loop getCFRunLoop],
    (CFStringRef)TestCommonMode);
#else
  [loop addCommonMode: TestCommonMode];
#endif

  testCommonModes(loop);
  testNewMode(loop);
  testRepeatingTimerCadence(loop);

  LEAVE_POOL

  return 0;
}
