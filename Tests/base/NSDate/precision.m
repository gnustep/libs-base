/* The current date is as precise as the system's clock, finer than a
   millisecond: something short can be timed by it.  On Windows it was the
   system time in whole milliseconds, so a millisecond's work took 0, 0.001
   or 0.002 seconds by it. */
#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDate.h>
#include <time.h>

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSTimeInterval	now = [[NSDate date] timeIntervalSince1970];
  NSTimeInterval	smallest = 1.0;
  int			i;

  PASS(now - (NSTimeInterval)time(NULL) > -2.0
    && now - (NSTimeInterval)time(NULL) < 2.0,
    "the current date is the system's time")

  /* The smallest step the date takes, over the next 100 it takes. */
  for (i = 0; i < 100; i++)
    {
      NSTimeInterval	before = [NSDate timeIntervalSinceReferenceDate];
      NSTimeInterval	after;

      do
	{
	  after = [NSDate timeIntervalSinceReferenceDate];
	}
      while (after == before);
      if (after - before < smallest)
	{
	  smallest = after - before;
	}
    }
  PASS(smallest < 0.0005,
    "the current date moves in steps finer than a millisecond (%g)", smallest)

  [arp release]; arp = nil;
  return 0;
}
