#import "ObjectTesting.h"
#import <Foundation/NSArchiver.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSTimeZone.h>
#include <float.h>
#include <math.h>
#include <string.h>

/* A date that is not one of NSDate's own, to compare against. */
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

static BOOL
sameBits(double a, double b)
{
  return memcmp(&a, &b, sizeof(double)) == 0;
}

/* Returns the number of ways in which a date made from ti fails to
 * carry it, reporting the first.
 */
static unsigned
check(NSTimeInterval ti, BOOL verbose)
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSDate		*d = [NSDate dateWithTimeIntervalSinceReferenceDate: ti];
  NSDate		*a = [[[NSDate alloc]
    initWithTimeIntervalSinceReferenceDate: ti] autorelease];
  RefDate		*r = [[[RefDate alloc]
    initWithTimeIntervalSinceReferenceDate: ti] autorelease];
  NSDate		*k;
  NSDate		*u;
  const char		*why = 0;
  unsigned		bad = 0;

  k = [NSKeyedUnarchiver unarchiveObjectWithData:
    [NSKeyedArchiver archivedDataWithRootObject: d]];
  u = [NSUnarchiver unarchiveObjectWithData:
    [NSArchiver archivedDataWithRootObject: d]];

  if (!sameBits([d timeIntervalSinceReferenceDate], ti))
    bad++, why = why ? why : "timeIntervalSinceReferenceDate";
  if (!sameBits([a timeIntervalSinceReferenceDate], ti))
    bad++, why = why ? why : "alloc/init";
  if (!sameBits([d timeIntervalSince1970], ti + NSTimeIntervalSince1970))
    bad++, why = why ? why : "timeIntervalSince1970";
  if (!sameBits([k timeIntervalSinceReferenceDate], ti))
    bad++, why = why ? why : "keyed archiving";
  if (!sameBits([u timeIntervalSinceReferenceDate], ti))
    bad++, why = why ? why : "archiving";
  if (![d isEqual: r] || ![r isEqual: d] || ![d isEqualToDate: r])
    bad++, why = why ? why : "isEqual:";
  if ([d compare: r] != NSOrderedSame || [r compare: d] != NSOrderedSame)
    bad++, why = why ? why : "compare:";
  if ([d timeIntervalSinceDate: r] != 0.0 && !isinf(ti))
    bad++, why = why ? why : "timeIntervalSinceDate:";
  if ([d hash] != [a hash] || [d hash] != [k hash])
    bad++, why = why ? why : "hash";
  if (bad > 0 && verbose)
    {
      fprintf(stderr, "%.17g (%a) comes back as %.17g: %s\n",
	ti, ti, [d timeIntervalSinceReferenceDate], why);
    }
  [arp release];
  return bad;
}

/* xorshift64*, so that the sweep is the same on every run. */
static uint64_t	state = 0x9E3779B97F4A7C15ULL;

static uint64_t
next(void)
{
  state ^= state >> 12;
  state ^= state << 25;
  state ^= state >> 27;
  return state * 0x2545F4914F6CDD1DULL;
}

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSTimeInterval	table[] = {
    0.0, -0.0, 1.0, -1.0, 2.0, -2.0, 0.5, 0.1, -0.1, 1.5,
    1e-300, -1e-300, 5e-324, -5e-324, DBL_MIN, -DBL_MIN,
    1e-30, 1e-20, 1e-10, 1e-6,
    0x1p-144, 0x1.fffffffffffffp-145, 0x1p-145, -0x1p-145,
    0x1.fffffffffffffp+111, 0x1p+112, -0x1p+112, 0x1p+113,
    978307200.0, 1e9, 1760000000.123456,
    63113990400.0, -63113817600.0,
    1e15, 1e20, 1e34, 1e35, 1e300, -1e300, DBL_MAX, -DBL_MAX,
    INFINITY, -INFINITY
  };
  unsigned		n = sizeof(table) / sizeof(*table);
  unsigned		failed = 0;
  unsigned		i;
  NSDate		*z;
  NSDate		*nz;

  [NSTimeZone setDefaultTimeZone: [NSTimeZone timeZoneForSecondsFromGMT: 0]];

  START_SET("intervals round-trip through NSDate")
    for (i = 0; i < n; i++)
      {
	if (check(table[i], YES) > 0)
	  failed++;
      }
    PASS(failed == 0, "every interval in the table round-trips exactly")

    failed = 0;
    for (i = 0; i < 100000; i++)
      {
	uint64_t	bits = next();
	double		ti;

	memcpy(&ti, &bits, sizeof(ti));
	if (isnan(ti))
	  continue;
	if (check(ti, failed < 10) > 0)
	  failed++;
      }
    PASS(failed == 0, "random bit patterns round-trip exactly")

    failed = 0;
    for (i = 0; i < 100000; i++)
      {
	double	ti = ((double)(next() >> 11) / 0x1p53 - 0.5) * 2e11;

	if (i % 2)
	  ti = round(ti);
	if (check(ti, failed < 10) > 0)
	  failed++;
      }
    PASS(failed == 0, "random dates within distant past and future round-trip")
  END_SET("intervals round-trip through NSDate")

  START_SET("dates near the reference date")
    z = [NSDate dateWithTimeIntervalSinceReferenceDate: 0.0];
    nz = [NSDate dateWithTimeIntervalSinceReferenceDate: -0.0];
    PASS([z timeIntervalSinceReferenceDate] == 0.0,
      "the reference date is 0 seconds from itself")
    PASS_EQUAL([z description], @"2001-01-01 00:00:00 +0000",
      "the reference date describes itself")
    PASS(![z isEqual: [NSDate dateWithTimeIntervalSinceReferenceDate: 2.0]],
      "the reference date is not two seconds later")
    PASS([z isEqual: nz] && [z hash] == [nz hash],
      "0 and -0 are the same date, with the same hash")
    PASS(signbit([nz timeIntervalSinceReferenceDate]),
      "-0 keeps its sign")
    PASS([z compare: [NSDate dateWithTimeIntervalSinceReferenceDate: 5e-324]]
      == NSOrderedAscending, "the smallest positive interval is later")
    PASS([[NSDate dateWithTimeIntervalSinceReferenceDate: 1e300]
      compare: [NSDate distantFuture]] == NSOrderedDescending,
      "1e300 is after the distant future")
    PASS([[NSDate dateWithTimeIntervalSinceReferenceDate: -INFINITY]
      compare: [NSDate distantPast]] == NSOrderedAscending,
      "-infinity is before the distant past")
  END_SET("dates near the reference date")

  [arp release]; arp = nil;
  return 0;
}
