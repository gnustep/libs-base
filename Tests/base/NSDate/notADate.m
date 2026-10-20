#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

/* Returns a date whose interval is what o's bits would decode to if it
 * were taken for a small date, or a plain date when there are none.
 */
static NSDate *
lookalike(id o)
{
  uintptr_t	one = (uintptr_t)[NSDate dateWithTimeIntervalSinceReferenceDate: 1];
  uintptr_t	tag = one & 7;
  uintptr_t	bits = (uintptr_t)o;

  if (tag == 0 || (bits & 7) == 0)
    {
      return [NSDate dateWithTimeIntervalSinceReferenceDate: 1];
    }
  return [NSDate dateWithTimeIntervalSinceReferenceDate:
    [(NSDate*)((bits & ~(uintptr_t)7) | tag) timeIntervalSinceReferenceDate]];
}

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  id			objs[] = {
    @"ab",
    [NSString stringWithUTF8String: "abc"],
    [NSNumber numberWithDouble: 1.5],
    [NSNumber numberWithFloat: 1.5],
    [NSNumber numberWithDouble: 1.0 / 3],
    [NSNumber numberWithInt: 7]
  };
  unsigned		i;

  START_SET("a date is not equal to an object that is not a date")
    for (i = 0; i < sizeof(objs) / sizeof(*objs); i++)
      {
	id	o = objs[i];
	NSDate	*d = lookalike(o);

	PASS(![d isEqual: o],
	  "a date is not equal to %s %s", object_getClassName(o),
	  [[o description] UTF8String])
	PASS_EXCEPTION([d compare: o], NSInvalidArgumentException,
	  "-compare: %s raises", object_getClassName(o))
	PASS_EXCEPTION([d timeIntervalSinceDate: o], NSInvalidArgumentException,
	  "-timeIntervalSinceDate: %s raises", object_getClassName(o))
	PASS_EXCEPTION([d laterDate: o], NSInvalidArgumentException,
	  "-laterDate: %s raises", object_getClassName(o))
	PASS_EXCEPTION([d earlierDate: o], NSInvalidArgumentException,
	  "-earlierDate: %s raises", object_getClassName(o))
      }
  END_SET("a date is not equal to an object that is not a date")

  [arp release]; arp = nil;
  return 0;
}
