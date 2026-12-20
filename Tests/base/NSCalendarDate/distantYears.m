#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSCalendarDate.h>
#import <Foundation/NSTimeZone.h>
#include <math.h>
#if !defined(_WIN32)
#include <unistd.h>
#endif

static NSTimeZone	*gmt;

static NSString *
describe(NSTimeInterval ti)
{
  NSCalendarDate	*d;

  d = [NSCalendarDate dateWithTimeIntervalSinceReferenceDate: ti];
  [d setTimeZone: gmt];
  return [d description];
}

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  /* Years with the interval of their 1 March, noon, and the day of the
   * week and of the year of that date, as macOS 15 gives them.
   */
  struct { NSInteger y; NSTimeInterval t; NSInteger dow; NSInteger doy; }
    years[] = {
      {1, -63108763200.0, 4, 60},
      {0, -63140299200.0, 3, 61},
      {-1, -63171921600.0, 1, 60},
      {-28, -64023912000.0, 3, 61},
      {-400, -75763080000.0, 3, 61},
      {-1168, -99998798400.0, 1, 61}
    };
  unsigned		i;

  /* Before years could be negative this did not return. */
#if !defined(_WIN32)
  alarm(60);
#endif
  gmt = [NSTimeZone timeZoneForSecondsFromGMT: 0];

  START_SET("dates before the year 1")
    PASS_EQUAL(describe(-63113904000.0), @"0001-01-01 00:00:00 +0000",
      "the first day of the year 1")
    PASS_EQUAL(describe(-63114076800.0), @"0000-12-30 00:00:00 +0000",
      "two days before it is in the year 0")
    PASS_EQUAL(describe(-6.4e10), @"-0028-12-03 06:13:20 +0000",
      "a date in the year -28")
    PASS_EQUAL(describe(-1e11), @"-1168-02-16 14:13:20 +0000",
      "a date in the year -1168")
    PASS_EQUAL(describe(-1e15), @"-31686738-06-29 22:13:20 +0000",
      "a date in the year -31686738")

    for (i = 0; i < sizeof(years) / sizeof(*years); i++)
      {
	NSCalendarDate	*d;
	NSCalendarDate	*n;

	d = [NSCalendarDate dateWithYear: years[i].y month: 3 day: 1
	  hour: 12 minute: 0 second: 0 timeZone: gmt];
	n = [d dateByAddingYears: 1 months: 0 days: 0
	  hours: 0 minutes: 0 seconds: 0];
	PASS([d timeIntervalSinceReferenceDate] == years[i].t,
	  "1 March %ld is %.0f seconds from the reference date",
	  (long)years[i].y, years[i].t)
	PASS([d yearOfCommonEra] == years[i].y
	  && [d monthOfYear] == 3 && [d dayOfMonth] == 1
	  && [d hourOfDay] == 12 && [d minuteOfHour] == 0,
	  "1 March %ld, noon, breaks into its parts", (long)years[i].y)
	PASS([d dayOfWeek] == years[i].dow && [d dayOfYear] == years[i].doy,
	  "1 March %ld is day %ld of its week and %ld of its year",
	  (long)years[i].y, (long)years[i].dow, (long)years[i].doy)
	PASS([n yearOfCommonEra] == years[i].y + 1 && [n monthOfYear] == 3
	  && [n dayOfMonth] == 1 && [n hourOfDay] == 12,
	  "a year after 1 March %ld is 1 March %ld",
	  (long)years[i].y, (long)years[i].y + 1)
      }
    PASS_EQUAL([[NSCalendarDate dateWithYear: 0 month: 2 day: 29
      hour: 0 minute: 0 second: 0 timeZone: gmt] description],
      @"0000-02-29 00:00:00 +0000", "the year 0 is a leap year")
  END_SET("dates before the year 1")

  START_SET("dates in distant years")
    PASS_EQUAL(describe(1e15), @"31690739-07-06 01:46:40 +0000",
      "a date in the year 31690739")
    PASS_EQUAL(describe(1e16), @"316889386-01-25 17:46:40 +0000",
      "a date in the year 316889386")
    if (sizeof(NSInteger) < 8)
      {
	SKIP("the last year is not the last int")
      }
    PASS_EQUAL(describe(1e20), @"2147483647-12-31 00:00:00 +0000",
      "a date after the last year an int holds is in that year")
    PASS_EQUAL(describe(INFINITY), @"2147483647-12-31 00:00:00 +0000",
      "so is an infinitely distant one")
    PASS_EQUAL(describe(-1e300), @"-2147483647-01-01 00:00:00 +0000",
      "and one before the first year an int holds is in that year")
  END_SET("dates in distant years")

  [arp release]; arp = nil;
  return 0;
}
