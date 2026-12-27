/*
 * dayLength.m - the length of a day across daylight saving changes.
 *
 * Every expected value is what macOS 15 returns for the same call, with the
 * same calendar (Gregorian, first weekday Sunday, one day in the first
 * week) and time zone.  Sao Paulo's clocks skipped midnight
 * on 2017-10-15 and repeated 23:00 on 2018-02-17; Havana's repeated
 * midnight on 2023-11-05.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSCALENDAR_SUPPORTED	GS_USE_ICU
#else
#define	NSCALENDAR_SUPPORTED	1 /* Assume Apple support */
#endif

#define	NONE	(-1.0e300)

static NSCalendar	*cal = nil;

static void
setup(NSString *zone, NSString *locale)
{
  RELEASE(cal);
  cal = [[NSCalendar alloc]
    initWithCalendarIdentifier: NSCalendarIdentifierGregorian];
  [cal setLocale: AUTORELEASE([[NSLocale alloc]
    initWithLocaleIdentifier: locale])];
  [cal setTimeZone: [NSTimeZone timeZoneWithName: zone]];
  [cal setFirstWeekday: 1];
  [cal setMinimumDaysInFirstWeek: 1];
}

static NSDate *
D(NSTimeInterval t)
{
  return [NSDate dateWithTimeIntervalSince1970: t];
}

static BOOL
is(NSDate *date, NSTimeInterval t)
{
  if (t == NONE)
    {
      return date == nil;
    }
  return date != nil && [date timeIntervalSince1970] == t;
}

int main()
{
  START_SET("NSCalendar day length")
    NSDate		*start;
    NSTimeInterval	length;
    BOOL		ok;

    if (!NSCALENDAR_SUPPORTED)
      SKIP("NSCalendar not supported\nThe ICU library was not available when GNUstep-base was built")


    setup(@"America/Sao_Paulo", @"pt_BR");
    start = nil;
    length = 0;
    ok = [cal rangeOfUnit: NSCalendarUnitDay startDate: &start
      interval: &length forDate: D(1508068800.0)];
    PASS(ok && is(start, 1508036400.0) && length == 82800.0,
      "a day without midnight is 23 hours from its first moment");
    ok = [cal rangeOfUnit: NSCalendarUnitDay startDate: &start
      interval: &length forDate: D(1518868800.0)];
    PASS(ok && is(start, 1518832800.0) && length == 90000.0,
      "a day with a repeated hour is 25 hours");
    setup(@"America/Havana", @"es_CU");
    ok = [cal rangeOfUnit: NSCalendarUnitDay startDate: &start
      interval: &length forDate: D(1699185600.0)];
    PASS(ok && is(start, 1699156800.0) && length == 90000.0,
      "a day with two midnights starts at the first and is 25 hours");

    RELEASE(cal);
  END_SET("NSCalendar day length")
  return 0;
}
