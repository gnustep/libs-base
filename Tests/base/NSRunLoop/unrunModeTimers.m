#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDebug.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSString.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSTimer.h>

/* A mode this test never runs, like a modal panel mode in a program that
 * shows no modal panel. */
static NSString * const unrunMode = @"GSTestUnrunMode";

@interface Pauser : NSObject
- (void) check: (id)ignored;
@end

@implementation Pauser
- (void) check: (id)ignored
{
}
@end

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  Pauser		*pauser = [[Pauser new] autorelease];
  NSArray		*modes;
  int			i;

  START_SET("NSRunLoop timers of modes that are not run")

  modes = [NSArray arrayWithObjects: NSDefaultRunLoopMode, unrunMode, nil];
  GSDebugAllocationActive(YES);

  /* The way a program waits for a pause in events: every event cancels the
   * pending check and schedules it again. */
  for (i = 0; i < 200; i++)
    {
      NSAutoreleasePool	*pool = [NSAutoreleasePool new];

      [NSObject cancelPreviousPerformRequestsWithTarget: pauser
					       selector: @selector(check:)
						 object: nil];
      [pauser performSelector: @selector(check:)
		   withObject: nil
		   afterDelay: 0.15
		      inModes: modes];
      [[NSRunLoop currentRunLoop]
	runMode: NSDefaultRunLoopMode
	beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.001]];
      [pool release];
    }

  PASS(GSDebugAllocationCount([NSTimer class]) < 10,
    "cancelled timers do not pile up in a mode that is not run (%d live)",
    GSDebugAllocationCount([NSTimer class]))

  END_SET("NSRunLoop timers of modes that are not run")

  [arp release];
  return 0;
}
