/*
 * components.m - components of a date and between dates, with nanoseconds,
 * eras and the calendar and time zone units.
 *
 * Every expected value is what macOS 15 returns for the same call, with the
 * same calendar (Gregorian, first weekday Sunday, one day in the first
 * week) and time zone.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSCALENDAR_SUPPORTED	GS_USE_ICU
#else
#define	NSCALENDAR_SUPPORTED	1 /* Assume Apple support */
#endif

#define	X	NSDateComponentUndefined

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

/* Whether c has exactly the values given for units, and no others. */
static BOOL
has(NSDateComponents *c, NSCalendarUnit units, const NSInteger *values)
{
  NSCalendarUnit	u;
  int			i = 0;

  if (c == nil)
    {
      return NO;
    }
  for (u = NSCalendarUnitEra; u <= NSCalendarUnitNanosecond; u <<= 1)
    {
      if (u == NSWeekCalendarUnit)
	{
	  continue;
	}
      if (units & u)
	{
	  if ([c valueForComponent: u] != values[i++])
	    {
	      return NO;
	    }
	}
      else if ([c valueForComponent: u] != X)
	{
	  return NO;
	}
    }
  return YES;
}

int main()
{
  START_SET("NSCalendar components")
    NSDateComponents	*c;
    NSDate		*d;
    NSInteger		e, y, m, dd;
    unsigned		i;

    if (!NSCALENDAR_SUPPORTED)
      SKIP("NSCalendar not supported\nThe ICU library was not available when GNUstep-base was built")


    /* 2024-12-30 23:30:15.123456789Z is Tuesday 31 December in Berlin. */
    setup(@"Europe/Berlin", @"de_DE");
    d = D(1735601415.0 + 0.123456789);
    {
      NSCalendarUnit	units[] = { NSCalendarUnitEra, NSCalendarUnitYear,
	NSCalendarUnitMonth, NSCalendarUnitDay, NSCalendarUnitHour,
	NSCalendarUnitMinute, NSCalendarUnitSecond, NSCalendarUnitNanosecond,
	NSCalendarUnitWeekday, NSCalendarUnitWeekdayOrdinal,
	NSCalendarUnitQuarter, NSCalendarUnitWeekOfMonth,
	NSCalendarUnitWeekOfYear, NSCalendarUnitYearForWeekOfYear };
      NSInteger		values[] = { 1, 2024, 12, 31, 0, 30, 15, 123456716,
	3, 5, 4, 5, 1, 2025 };
      NSInteger		all[] = { 1, 2024, 12, 31, 0, 30, 15, 3, 5, 4, 5, 1,
	2025, 123456716 };
      NSInteger		tokyo[] = { 1, 2024, 12, 31, 8, 30, 15, 3, 5, 4, 5, 1,
	2025, 123456716 };
      NSInteger		day[] = { 31 };

      for (i = 0; i < sizeof(units) / sizeof(units[0]); i++)
	{
	  PASS([cal component: units[i] fromDate: d] == values[i],
	    "-component:fromDate: unit %lx", (unsigned long)units[i]);
	}
      c = [cal components: NSCalendarUnitEra | NSCalendarUnitYear
	| NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour
	| NSCalendarUnitMinute | NSCalendarUnitSecond | NSCalendarUnitWeekday
	| NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter
	| NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
	| NSCalendarUnitYearForWeekOfYear | NSCalendarUnitNanosecond
		 fromDate: d];
      PASS(has(c, NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth
	| NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute
	| NSCalendarUnitSecond | NSCalendarUnitWeekday
	| NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter
	| NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
	| NSCalendarUnitYearForWeekOfYear | NSCalendarUnitNanosecond, all),
	"-components:fromDate: gives nanoseconds, not milliseconds");
      c = [cal components: NSCalendarUnitCalendar | NSCalendarUnitTimeZone
	| NSCalendarUnitDay fromDate: d];
      PASS(has(c, NSCalendarUnitDay, day)
	&& [[[c calendar] calendarIdentifier] isEqual: @"gregorian"]
	&& [[[c timeZone] name] isEqual: @"Europe/Berlin"],
	"-components:fromDate: sets the calendar and time zone asked for");
      PASS([cal component: NSCalendarUnitNanosecond fromDate: D(-0.25)]
	== 750000000
	&& [cal component: NSCalendarUnitSecond fromDate: D(-0.25)] == 59,
	"-component:fromDate: before 1970 counts nanoseconds up from the second");

      e = y = m = dd = -1;
      [cal getEra: &e year: &y month: &m day: &dd fromDate: d];
      PASS(e == 1 && y == 2024 && m == 12 && dd == 31,
	"-getEra:year:month:day:fromDate:");
      e = y = m = dd = -1;
      [cal getEra: &e yearForWeekOfYear: &y weekOfYear: &m weekday: &dd
	fromDate: d];
      PASS(e == 1 && y == 2025 && m == 1 && dd == 3,
	"-getEra:yearForWeekOfYear:weekOfYear:weekday:fromDate:");
      e = y = m = dd = -1;
      [cal getHour: &e minute: &y second: &m nanosecond: &dd fromDate: d];
      PASS(e == 0 && y == 30 && m == 15 && dd == 123456716,
	"-getHour:minute:second:nanosecond:fromDate:");
      [cal getHour: NULL minute: NULL second: NULL nanosecond: &dd
	fromDate: D(0.5)];
      PASS(dd == 500000000,
	"-getHour:minute:second:nanosecond:fromDate: half a second is"
	" 500000000 nanoseconds");
    }

    setup(@"America/New_York", @"en_US");
    {
      NSInteger	ymd[] = { 0, 1, 1 };
      NSInteger	md[] = { -1, -1 };
      NSInteger	dh[] = { 1, 0 };
      NSInteger	h[] = { 23 };
      NSInteger	wd[] = { 5, 2 };
      NSInteger	sns[] = { 2, 750000000 };
      NSInteger	ey[] = { 0, 24 };
      NSInteger	w[] = { 19 };
      NSInteger	day[] = { 19 };

      PASS(has([cal components: NSCalendarUnitYear | NSCalendarUnitMonth
	| NSCalendarUnitDay fromDate: D(1706720400.0) toDate: D(1709312400.0)
	options: 0], NSCalendarUnitYear | NSCalendarUnitMonth
	| NSCalendarUnitDay, ymd),
	"-components:fromDate:toDate:options: 31 January to 1 March");
      PASS(has([cal components: NSCalendarUnitMonth | NSCalendarUnitDay
	fromDate: D(1709312400.0) toDate: D(1706720400.0) options: 0],
	NSCalendarUnitMonth | NSCalendarUnitDay, md),
	"-components:fromDate:toDate:options: backwards");
      PASS(has([cal components: NSCalendarUnitDay | NSCalendarUnitHour
	fromDate: D(1710003600.0) toDate: D(1710086400.0) options: 0],
	NSCalendarUnitDay | NSCalendarUnitHour, dh),
	"-components:fromDate:toDate:options: a day of 23 hours is a day");
      PASS(has([cal components: NSCalendarUnitHour
	fromDate: D(1710003600.0) toDate: D(1710086400.0) options: 0],
	NSCalendarUnitHour, h),
	"-components:fromDate:toDate:options: a day of 23 hours in hours");
      PASS(has([cal components: NSCalendarUnitWeekOfYear | NSCalendarUnitDay
	fromDate: D(1709312400.0) toDate: D(1710954000.0) options: 0],
	NSCalendarUnitDay | NSCalendarUnitWeekOfYear, wd),
	"-components:fromDate:toDate:options: weeks and days");
      PASS(has([cal components: NSCalendarUnitSecond | NSCalendarUnitNanosecond
	fromDate: D(1709312400.0) toDate: D(1709312402.75) options: 0],
	NSCalendarUnitSecond | NSCalendarUnitNanosecond, sns),
	"-components:fromDate:toDate:options: nanoseconds");
      PASS(has([cal components: NSCalendarUnitEra | NSCalendarUnitYear
	fromDate: D(947955600.0) toDate: D(1732122000.0) options: 0],
	NSCalendarUnitEra | NSCalendarUnitYear, ey),
	"-components:fromDate:toDate:options: era and year");
      PASS(has([cal components: NSCalendarUnitWeekday
	fromDate: D(1709312400.0) toDate: D(1710954000.0) options: 0],
	NSCalendarUnitWeekday, w),
	"-components:fromDate:toDate:options: weekdays count days");
      c = [cal components: NSCalendarUnitCalendar | NSCalendarUnitDay
	fromDate: D(1709312400.0) toDate: D(1710954000.0) options: 0];
      PASS(has(c, NSCalendarUnitDay, day) && [c calendar] != nil,
	"-components:fromDate:toDate:options: sets the calendar asked for");
    }

    RELEASE(cal);
  END_SET("NSCalendar components")
  return 0;
}
