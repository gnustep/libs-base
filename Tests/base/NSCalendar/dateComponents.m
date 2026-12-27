/*
 * dateComponents.m - the validity and equality of date components.
 *
 * Every expected value is what macOS 15 returns for the same call, with the
 * same calendar (Gregorian, first weekday Sunday, one day in the first
 * week) and time zone.  New York skipped 02:00-03:00 on
 * 2024-03-10.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSCALENDAR_SUPPORTED	GS_USE_ICU
#else
#define	NSCALENDAR_SUPPORTED	1 /* Assume Apple support */
#endif

#define	X	NSDateComponentUndefined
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

static NSDateComponents *
YMD(NSInteger y, NSInteger mo, NSInteger d, NSInteger h, NSInteger mi,
  NSInteger s)
{
  NSDateComponents	*c = AUTORELEASE([NSDateComponents new]);

  [c setYear: y];
  [c setMonth: mo];
  [c setDay: d];
  [c setHour: h];
  [c setMinute: mi];
  [c setSecond: s];
  return c;
}

int main()
{
  START_SET("NSCalendar date components")
    NSDateComponents	*c;

    if (!NSCALENDAR_SUPPORTED)
      SKIP("NSCalendar not supported\nThe ICU library was not available when GNUstep-base was built")


    setup(@"UTC", @"en_US");
    c = YMD(2024, 2, 30, X, X, X);
    PASS(![c isValidDate], "-isValidDate without a calendar");
    PASS(![c isValidDateInCalendar: cal], "-isValidDateInCalendar: 30 February");
    [c setCalendar: cal];
    PASS(![c isValidDate], "-isValidDate 30 February");
    PASS(is([c date], 1709251200.0), "-date of 30 February is 1 March");
    PASS([YMD(2024, 2, 29, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 29 February 2024");
    PASS(![YMD(2023, 2, 29, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 29 February 2023");
    PASS(![YMD(2024, 1, 1, 24, 0, 0) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 24:00");
    PASS(![YMD(2024, 1, 1, 23, 60, 0) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 23:60");
    PASS(![YMD(X, 13, X, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: month 13");
    PASS([YMD(X, 12, X, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: month 12");
    PASS([YMD(X, X, 31, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: day 31");
    PASS(![YMD(X, 2, 31, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 31 February");
    PASS([YMD(X, X, X, X, X, X) isValidDateInCalendar: cal],
      "-isValidDateInCalendar: no components");
    c = YMD(2024, 1, 1, X, X, X);
    [c setWeekday: 2];
    PASS([c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 1 January 2024 is a Monday");
    [c setWeekday: 3];
    PASS(![c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: 1 January 2024 is not a Tuesday");
    c = YMD(2024, 1, 1, X, X, X);
    [c setNanosecond: 999999999];
    PASS([c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: nanosecond 999999999");
    [c setNanosecond: 1000000000];
    PASS(![c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: nanosecond 1000000000");
    c = YMD(2024, 3, 10, 2, 30, 0);
    [c setTimeZone: [NSTimeZone timeZoneWithName: @"America/New_York"]];
    PASS(![c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: a time skipped in the components' time zone");
    c = YMD(2024, 1, 1, X, X, X);
    [c setQuarter: 2];
    PASS(![c isValidDateInCalendar: cal],
      "-isValidDateInCalendar: a quarter the date is not in");

    c = YMD(X, X, X, X, X, X);
    PASS([c valueForComponent: NSCalendarUnitDay] == X,
      "-valueForComponent: a unit not set");
    PASS([c valueForComponent: NSCalendarUnitCalendar] == X,
      "-valueForComponent: the calendar unit");
    PASS([c valueForComponent: NSCalendarUnitDay | NSCalendarUnitMonth] == X,
      "-valueForComponent: two units");
    [c setValue: 5 forComponent: NSCalendarUnitDay | NSCalendarUnitMonth];
    PASS([c day] == X && [c month] == X,
      "-setValue:forComponent: two units sets nothing");
    [c setValue: 7 forComponent: NSCalendarUnitWeekOfYear];
    PASS([c weekOfYear] == 7, "-setValue:forComponent: week of year");

    c = YMD(2024, 1, 1, 10, X, X);
    [c setCalendar: cal];
    [c setTimeZone: [NSTimeZone timeZoneWithName: @"Asia/Tokyo"]];
    PASS(is([c date], 1704070800.0), "-date uses the components' time zone");
    PASS([YMD(2024, 1, 1, 10, X, X) date] == nil, "-date without a calendar");
    PASS_EQUAL(YMD(2024, 1, 1, 10, X, X), YMD(2024, 1, 1, 10, X, X),
      "-isEqual: the same components");
    PASS(![YMD(2024, 1, 1, 10, X, X) isEqual: YMD(2024, 1, 1, 11, X, X)],
      "-isEqual: different components");
    PASS([YMD(2024, 1, 1, 10, X, X) hash] == [YMD(2024, 1, 1, 10, X, X) hash],
      "-hash of equal components");
    c = [cal components: NSCalendarUnitMonth fromDate: D(1710513930.0)];
    PASS([c isLeapMonth] == NO, "-isLeapMonth");

    RELEASE(cal);
  END_SET("NSCalendar date components")
  return 0;
}
