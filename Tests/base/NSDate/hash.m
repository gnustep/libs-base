#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSCalendarDate.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSValue.h>
#include <float.h>
#include <math.h>

/* A date that is not one of NSDate's own. */
@interface RefDate : NSDate
{
  NSTimeInterval	t;
}
@end

@implementation RefDate
- (id) initWithTimeIntervalSinceReferenceDate: (NSTimeInterval)secs
{
  t = secs;
  return self;
}
- (NSTimeInterval) timeIntervalSinceReferenceDate
{
  return t;
}
@end

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSTimeInterval	table[] = {
    0.0, -0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5, 2.0, -2.0, 0.001,
    1e-30, 1e-6, 761234567.0, 761234567.891, -761234567.891, 1e9,
    4294967296.5, 63113904000.0, -63114076800.0, 1e15, 1e20, 1e33,
    1e300, DBL_MAX, INFINITY, -INFINITY
  };
  unsigned		n = sizeof(table) / sizeof(*table);
  NSMutableArray	*dates = [NSMutableArray array];
  NSMutableSet		*set = [NSMutableSet set];
  NSMutableSet		*hashes = [NSMutableSet set];
  NSDate		*d1;
  NSDate		*d2;
  unsigned		i;
  unsigned		j;
  unsigned		bad;

  for (i = 0; i < n; i++)
    {
      NSTimeInterval	ti = table[i];

      [dates addObject: [NSDate dateWithTimeIntervalSinceReferenceDate: ti]];
      [dates addObject: AUTORELEASE([[RefDate alloc]
	initWithTimeIntervalSinceReferenceDate: ti])];
      [dates addObject: [NSCalendarDate
	dateWithTimeIntervalSinceReferenceDate: ti]];
    }

  START_SET("equal dates have equal hashes")
    bad = 0;
    for (i = 0; i < [dates count]; i++)
      {
	NSDate	*a = [dates objectAtIndex: i];

	for (j = 0; j < [dates count]; j++)
	  {
	    NSDate	*b = [dates objectAtIndex: j];

	    if ([a isEqual: b] && [a hash] != [b hash])
	      {
		if (bad++ < 10)
		  {
		    fprintf(stderr, "%s %.17g and %s %.17g are equal,"
		      " with hashes %lu and %lu\n",
		      object_getClassName(a), [a timeIntervalSinceReferenceDate],
		      object_getClassName(b), [b timeIntervalSinceReferenceDate],
		      (unsigned long)[a hash], (unsigned long)[b hash]);
		  }
	      }
	  }
      }
    PASS(bad == 0, "dates of different classes that are equal hash alike")

    d1 = AUTORELEASE([[RefDate alloc]
      initWithTimeIntervalSinceReferenceDate: 0.0]);
    d2 = AUTORELEASE([[RefDate alloc]
      initWithTimeIntervalSinceReferenceDate: -0.0]);
    PASS([d1 hash] == [d2 hash],
      "0 and -0 hash alike")

    for (i = 0; i < 1000; i++)
      {
	[set addObject: [NSDate
	  dateWithTimeIntervalSinceReferenceDate: 761234567.0 + i * 0.25]];
      }
    bad = 0;
    for (i = 0; i < 1000; i++)
      {
	NSTimeInterval	ti = 761234567.0 + i * 0.25;
	RefDate		*r;

	r = [[RefDate alloc] initWithTimeIntervalSinceReferenceDate: ti];
	if (![set containsObject: r])
	  bad++;
	if (![set containsObject:
	  [NSCalendarDate dateWithTimeIntervalSinceReferenceDate: ti]])
	  bad++;
	RELEASE(r);
      }
    PASS(bad == 0, "a set of dates finds equal dates of other classes")
  END_SET("equal dates have equal hashes")

  START_SET("dates within a second hash apart")
    for (i = 0; i < 1000; i++)
      {
	NSTimeInterval	ti = 761234567.0 + i / 1000.0;
	RefDate		*r;

	r = [[RefDate alloc] initWithTimeIntervalSinceReferenceDate: ti];
	[hashes addObject: [NSNumber numberWithUnsignedInteger: [r hash]]];
	[hashes addObject: [NSNumber numberWithUnsignedInteger:
	  [[NSDate dateWithTimeIntervalSinceReferenceDate: -ti] hash]]];
	RELEASE(r);
      }
    PASS([hashes count] == 2000,
      "2000 dates a millisecond apart have 2000 hashes")
  END_SET("dates within a second hash apart")

  [arp release]; arp = nil;
  return 0;
}
