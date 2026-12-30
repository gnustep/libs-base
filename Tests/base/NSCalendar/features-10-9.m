/*
 * features-10-9.m - the 10.9 additions to NSCalendar other than the
 * searches.
 *
 * Every expected value is what macOS 15 returns for the same call, with the
 * same calendar (Gregorian, first weekday Sunday, one day in the first
 * week) and time zone.  Sao Paulo's clocks skipped midnight on 2017-10-15
 * and repeated 23:00 on 2018-02-17; Havana's repeated midnight on
 * 2023-11-05; Apia skipped 2011-12-30 altogether; New York skipped
 * 02:00-03:00 on 2024-03-10 and repeated 01:00-02:00 on 2024-11-03.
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

typedef struct {
  const char	*zone;
  double	date;
  double	start;
} StartOfDay;

static StartOfDay	starts[] = {
  { "UTC", 1710510330.5 /* 2024-03-15 13:45:30.5Z */,
    1710460800.0 /* 2024-03-15 00:00 */ },
  { "America/Sao_Paulo", 1508068800.0 /* 2017-10-15 12:00Z */,
    1508036400.0 /* 2017-10-15 01:00 -02, no midnight */ },
  { "America/Sao_Paulo", 1508038200.0 /* 2017-10-15 03:30Z */,
    1508036400.0 /* 2017-10-15 01:00 -02, no midnight */ },
  { "America/Sao_Paulo", 1507982400.0 /* 2017-10-14 12:00Z */,
    1507950000.0 /* 2017-10-14 00:00 -03 */ },
  { "America/Sao_Paulo", 1518868800.0 /* 2018-02-17 12:00Z */,
    1518832800.0 /* 2018-02-17 00:00 -02 */ },
  { "America/Sao_Paulo", 1518921000.0 /* 2018-02-18 02:30Z */,
    1518832800.0 /* 2018-02-17 00:00 -02: the repeated 23:00 */ },
  { "America/Sao_Paulo", 1518955200.0 /* 2018-02-18 12:00Z */,
    1518922800.0 /* 2018-02-18 00:00 -03 */ },
  { "America/Havana", 1699185600.0 /* 2023-11-05 12:00Z */,
    1699156800.0 /* 2023-11-05 00:00 -04, the first of two */ },
  { "America/Havana", 1678622400.0 /* 2023-03-12 12:00Z */,
    1678597200.0 /* 2023-03-12 00:00 -05 */ },
  { "Pacific/Apia", 1325332800.0 /* 2011-12-31 12:00Z */,
    1325325600.0 /* 2011-12-31 00:00 +14 */ },
  { "Pacific/Apia", 1325239200.0 /* 2011-12-30 10:00Z */,
    1325239200.0 /* 2011-12-31 00:00 +14, after 2011-12-29 */ },
  { "America/New_York", 1710072000.0 /* 2024-03-10 12:00Z */,
    1710046800.0 /* 2024-03-10 00:00 EST */ },
  { "America/New_York", 1730635200.0 /* 2024-11-03 12:00Z */,
    1730606400.0 /* 2024-11-03 00:00 EDT */ },
  { "America/New_York", 1704085199.0 /* 2024-01-01 04:59:59Z */,
    1703998800.0 /* 2023-12-31 00:00 EST */ },
};

typedef struct {
  double		date1;
  double		date2;
  NSCalendarUnit	unit;
  NSComparisonResult	order;
} Granularity;

static Granularity	granularities[] = {
  { 1710513930.0, 1710513930.0, NSCalendarUnitEra, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitYear, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitYearForWeekOfYear, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitMonth, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitWeekOfYear, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitWeekOfMonth, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitWeekdayOrdinal, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitDay, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitWeekday, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitHour, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitMinute, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitSecond, 0 },
  { 1710513930.0, 1710513930.0, NSCalendarUnitNanosecond, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitEra, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitYear, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitYearForWeekOfYear, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitMonth, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitWeekOfYear, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitWeekOfMonth, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitWeekdayOrdinal, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitDay, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitWeekday, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitHour, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitMinute, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitSecond, 0 },
  { 1710513930.0, 1710513930.3, NSCalendarUnitNanosecond, -1 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitEra, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitYear, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitYearForWeekOfYear, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitMonth, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitWeekOfYear, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitWeekOfMonth, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitWeekdayOrdinal, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitDay, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitWeekday, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitHour, 0 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitMinute, -1 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitSecond, -1 },
  { 1710513930.0, 1710514799.0, NSCalendarUnitNanosecond, -1 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitEra, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitYear, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitYearForWeekOfYear, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitMonth, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitWeekOfYear, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitWeekOfMonth, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitWeekdayOrdinal, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitDay, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitWeekday, 0 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitHour, -1 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitMinute, -1 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitSecond, -1 },
  { 1710513930.0, 1710558000.0, NSCalendarUnitNanosecond, -1 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitEra, 0 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitYear, 0 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitYearForWeekOfYear, 0 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitMonth, 0 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitWeekOfYear, 0 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitWeekOfMonth, 0 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitWeekdayOrdinal, 0 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitDay, -1 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitWeekday, -1 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitHour, -1 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitMinute, -1 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitSecond, -1 },
  { 1710513930.0, 1710561600.0, NSCalendarUnitNanosecond, -1 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitEra, 0 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitYear, 0 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitYearForWeekOfYear, 0 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitMonth, 0 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitWeekOfYear, -1 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitWeekOfMonth, -1 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitWeekdayOrdinal, 0 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitDay, -1 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitWeekday, -1 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitHour, -1 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitMinute, -1 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitSecond, -1 },
  { 1710513930.0, 1710648000.0, NSCalendarUnitNanosecond, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitEra, 0 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitYear, 0 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitYearForWeekOfYear, 0 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitMonth, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitWeekOfYear, 0 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitWeekOfMonth, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitWeekdayOrdinal, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitDay, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitWeekday, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitHour, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitMinute, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitSecond, -1 },
  { 1711893600.0, 1711980000.0, NSCalendarUnitNanosecond, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitEra, 0 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitYear, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitYearForWeekOfYear, 0 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitMonth, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitWeekOfYear, 0 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitWeekOfMonth, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitWeekdayOrdinal, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitDay, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitWeekday, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitHour, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitMinute, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitSecond, -1 },
  { 1735653600.0, 1735740000.0, NSCalendarUnitNanosecond, -1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitEra, 0 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitYear, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitYearForWeekOfYear, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitMonth, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitWeekOfYear, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitWeekOfMonth, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitWeekdayOrdinal, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitDay, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitWeekday, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitHour, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitMinute, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitSecond, 1 },
  { 1710513930.0, 1678891530.0, NSCalendarUnitNanosecond, 1 },
};

int main()
{
  START_SET("NSCalendar 10.9 features")
    NSDateComponents	*c;
    NSDate		*d;
    unsigned		i;

    if (!NSCALENDAR_SUPPORTED)
      SKIP("NSCalendar not supported\nThe ICU library was not available when GNUstep-base was built")

    /* -startOfDayForDate: is the first moment of the day, where there is
     * no midnight or two. */
    for (i = 0; i < sizeof(starts) / sizeof(starts[0]); i++)
      {
	setup([NSString stringWithUTF8String: starts[i].zone], @"en_US");
	PASS(is([cal startOfDayForDate: D(starts[i].date)], starts[i].start),
	  "-startOfDayForDate: %.1f in %s", starts[i].date, starts[i].zone);
      }

    setup(@"America/New_York", @"en_US");
    PASS(![cal isDate: D(1710046740.0) inSameDayAsDate: D(1710046800.0)],
      "-isDate:inSameDayAsDate: 23:59 and the next midnight");
    PASS([cal isDate: D(1710046800.0) inSameDayAsDate: D(1710129540.0)],
      "-isDate:inSameDayAsDate: both ends of a 23 hour day");
    PASS(![cal isDate: D(1710046800.0) inSameDayAsDate: D(1710129600.0)],
      "-isDate:inSameDayAsDate: midnight and the next midnight");
    {
      NSDate	*now = [NSDate date];
      NSDate	*sod = [cal startOfDayForDate: now];

      PASS([cal isDateInToday: now], "-isDateInToday: now");
      PASS([cal isDateInToday: sod], "-isDateInToday: start of today");
      PASS(![cal isDateInToday: [sod dateByAddingTimeInterval: -1]],
	"-isDateInToday: a second before today");
      PASS([cal isDateInYesterday: [sod dateByAddingTimeInterval: -1]],
	"-isDateInYesterday: a second before today");
      PASS(![cal isDateInYesterday: sod],
	"-isDateInYesterday: start of today");
      PASS(![cal isDateInTomorrow: now], "-isDateInTomorrow: now");
      PASS([cal isDateInTomorrow: [cal dateByAddingUnit: NSCalendarUnitDay
	value: 1 toDate: now options: 0]],
	"-isDateInTomorrow: a day from now");
      PASS([cal isDateInYesterday: [cal dateByAddingUnit: NSCalendarUnitDay
	value: -1 toDate: now options: 0]],
	"-isDateInYesterday: a day ago");
    }

    for (i = 0; i < sizeof(granularities) / sizeof(granularities[0]); i++)
      {
	Granularity	*g = &granularities[i];

	PASS([cal compareDate: D(g->date1) toDate: D(g->date2)
	  toUnitGranularity: g->unit] == g->order
	  && [cal isDate: D(g->date1) equalToDate: D(g->date2)
	  toUnitGranularity: g->unit] == (g->order == NSOrderedSame),
	  "-compareDate:toDate:toUnitGranularity: %.1f %.1f unit %lx",
	  g->date1, g->date2, (unsigned long)g->unit);
      }

    setup(@"Europe/Berlin", @"de_DE");
    {
      NSInteger		tokyo[] = { 1, 2024, 12, 31, 8, 30, 15, 3, 5, 4, 5, 1,
	2025, 123456716 };

      /* 2024-12-30 23:30:15.123456789Z is Tuesday 31 December in Berlin. */
      d = D(1735601415.0 + 0.123456789);
      c = [cal componentsInTimeZone: [NSTimeZone timeZoneWithName: @"Asia/Tokyo"]
			   fromDate: d];
      PASS(has(c, NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth
	| NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute
	| NSCalendarUnitSecond | NSCalendarUnitWeekday
	| NSCalendarUnitWeekdayOrdinal | NSCalendarUnitQuarter
	| NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear
	| NSCalendarUnitYearForWeekOfYear | NSCalendarUnitNanosecond, tokyo)
	&& [[[c calendar] calendarIdentifier] isEqual: @"gregorian"]
	&& [[[c timeZone] name] isEqual: @"Asia/Tokyo"]
	&& [[[cal timeZone] name] isEqual: @"Europe/Berlin"],
	"-componentsInTimeZone:fromDate: gives everything in that time zone");
    }

    setup(@"UTC", @"en_US");
    {
      NSInteger		d30[] = { 30 };
      NSInteger		md[] = { 1, 1 };
      NSInteger		mi[] = { 105 };
      NSInteger		yd[] = { 24, 0 };
      NSInteger		h[] = { 23 };
      NSDateComponents	*a = YMD(2024, 3, 9, 12, 0, 0);
      NSDateComponents	*b = YMD(2024, 3, 10, 12, 0, 0);

      PASS(has([cal components: NSCalendarUnitDay
	fromDateComponents: YMD(2024, 1, 31, X, X, X)
	toDateComponents: YMD(2024, 3, 1, X, X, X) options: 0],
	NSCalendarUnitDay, d30),
	"-components:fromDateComponents:toDateComponents:options: days");
      PASS(has([cal components: NSCalendarUnitMonth | NSCalendarUnitDay
	fromDateComponents: YMD(2024, 1, 31, X, X, X)
	toDateComponents: YMD(2024, 3, 1, X, X, X) options: 0],
	NSCalendarUnitMonth | NSCalendarUnitDay, md),
	"-components:fromDateComponents:toDateComponents:options: months");
      PASS(has([cal components: NSCalendarUnitMinute
	fromDateComponents: YMD(X, X, X, 10, 15, X)
	toDateComponents: YMD(X, X, X, 12, 0, X) options: 0],
	NSCalendarUnitMinute, mi),
	"-components:fromDateComponents:toDateComponents:options: times");
      PASS(has([cal components: NSCalendarUnitYear | NSCalendarUnitDay
	fromDateComponents: YMD(2000, X, X, X, X, X)
	toDateComponents: YMD(2024, X, X, X, X, X) options: 0],
	NSCalendarUnitYear | NSCalendarUnitDay, yd),
	"-components:fromDateComponents:toDateComponents:options: years");
      [a setTimeZone: [NSTimeZone timeZoneWithName: @"America/New_York"]];
      [b setTimeZone: [NSTimeZone timeZoneWithName: @"America/New_York"]];
      PASS(has([cal components: NSCalendarUnitHour
	fromDateComponents: a toDateComponents: b options: 0],
	NSCalendarUnitHour, h),
	"-components:fromDateComponents:toDateComponents:options: uses the"
	" components' time zone");
    }

    PASS(is([cal dateWithEra: 1 year: 2024 month: 2 day: 29 hour: 13
      minute: 14 second: 15 nanosecond: 500000000], 1709212455.5),
      "-dateWithEra:year:month:day:hour:minute:second:nanosecond:");
    PASS(is([cal dateWithEra: 1 year: 2023 month: 2 day: 29 hour: 0
      minute: 0 second: 0 nanosecond: 0], 1677628800.0),
      "-dateWithEra:year:month:day:hour:minute:second:nanosecond: 29 February"
      " 2023 is 1 March");
    PASS(is([cal dateWithEra: 1 year: 2024 month: 13 day: 1 hour: 0
      minute: 0 second: 0 nanosecond: 0], 1735689600.0),
      "-dateWithEra:year:month:day:hour:minute:second:nanosecond: month 13");
    PASS(is([cal dateWithEra: 1 year: 2024 month: 1 day: 1 hour: 25
      minute: 0 second: 0 nanosecond: 0], 1704157200.0),
      "-dateWithEra:year:month:day:hour:minute:second:nanosecond: hour 25");
    PASS(is([cal dateWithEra: 0 year: 1 month: 1 day: 1 hour: 0
      minute: 0 second: 0 nanosecond: 0], -62167392000.0),
      "-dateWithEra:year:month:day:hour:minute:second:nanosecond: 1 BC");
    PASS(is([cal dateWithEra: 1 yearForWeekOfYear: 2021 weekOfYear: 1
      weekday: 2 hour: 0 minute: 0 second: 0 nanosecond: 0], 1609113600.0),
      "-dateWithEra:yearForWeekOfYear:...: Monday of week 1 of 2021");
    PASS(is([cal dateWithEra: 1 yearForWeekOfYear: 2021 weekOfYear: 53
      weekday: 1 hour: 0 minute: 0 second: 0 nanosecond: 0], 1640476800.0),
      "-dateWithEra:yearForWeekOfYear:...: Sunday of week 53 of 2021");
    [cal setFirstWeekday: 2];
    [cal setMinimumDaysInFirstWeek: 4];
    PASS(is([cal dateWithEra: 1 yearForWeekOfYear: 2021 weekOfYear: 1
      weekday: 2 hour: 6 minute: 7 second: 8 nanosecond: 0], 1609740428.0),
      "-dateWithEra:yearForWeekOfYear:...: ISO week 1 of 2021");
    PASS(is([cal dateWithEra: 1 yearForWeekOfYear: 2020 weekOfYear: 53
      weekday: 6 hour: 0 minute: 0 second: 0 nanosecond: 0], 1609459200.0),
      "-dateWithEra:yearForWeekOfYear:...: ISO week 53 of 2020");
    setup(@"America/Sao_Paulo", @"pt_BR");
    PASS(is([cal dateWithEra: 1 year: 2017 month: 10 day: 15 hour: 0
      minute: 0 second: 0 nanosecond: 0], 1508036400.0),
      "-dateWithEra:year:...: a skipped midnight is the moment after");
    PASS(is([cal dateWithEra: 1 year: 2017 month: 10 day: 15 hour: 0
      minute: 30 second: 0 nanosecond: 0], 1508038200.0),
      "-dateWithEra:year:...: a skipped time moves on by the gap");
    PASS(is([cal dateWithEra: 1 year: 2018 month: 2 day: 17 hour: 23
      minute: 30 second: 0 nanosecond: 0], 1518917400.0),
      "-dateWithEra:year:...: a repeated time is the first");
    setup(@"America/New_York", @"en_US");
    PASS(is([cal dateWithEra: 1 year: 2024 month: 3 day: 10 hour: 2
      minute: 30 second: 0 nanosecond: 0], 1710055800.0),
      "-dateWithEra:year:...: 02:30 in New York's gap");
    PASS(is([cal dateWithEra: 1 year: 2024 month: 11 day: 3 hour: 1
      minute: 30 second: 0 nanosecond: 0], 1730611800.0),
      "-dateWithEra:year:...: 01:30 in New York's repeated hour is the first");
    setup(@"America/Havana", @"es_CU");
    PASS(is([cal dateWithEra: 1 year: 2023 month: 11 day: 5 hour: 0
      minute: 30 second: 0 nanosecond: 0], 1699158600.0),
      "-dateWithEra:year:...: the first of Havana's two 00:30s");

    setup(@"America/New_York", @"en_US");
    {
      struct { NSCalendarUnit unit; NSInteger value; double date;
	NSUInteger options; double expected; const char *name; } adds[] = {
	{ NSCalendarUnitMonth, 1, 1706720400.0, 0, 1709226000.0,
	  "a month from 31 January is 29 February" },
	{ NSCalendarUnitDay, 1, 1710003600.0, 0, 1710086400.0,
	  "a day keeps the time of day over a gap" },
	{ NSCalendarUnitHour, 24, 1710003600.0, 0, 1710090000.0,
	  "24 hours over a gap is 25 on the clock" },
	{ NSCalendarUnitDay, 1, 1706720400.0, NSCalendarWrapComponents,
	  1704128400.0, "a day wrapped from 31 January is 1 January" },
	{ NSCalendarUnitMonth, 1, 1734282000.0, NSCalendarWrapComponents,
	  1705338000.0, "a month wrapped from December is January" },
	{ NSCalendarUnitYear, -1, 1709226000.0, 0, 1677603600.0,
	  "a year back from 29 February is 28 February" },
	{ NSCalendarUnitWeekOfYear, 2, 1709312400.0, 0, 1710518400.0,
	  "two weeks" },
	{ NSCalendarUnitWeekday, 3, 1709312400.0, 0, 1709571600.0,
	  "three weekdays are three days" },
	{ NSCalendarUnitQuarter, 1, 1709312400.0, 0, 1709312400.0,
	  "a quarter is not added" },
	{ NSCalendarUnitNanosecond, 1500000000, 1709312400.0, 0, 1709312401.5,
	  "1500000000 nanoseconds" },
	{ NSCalendarUnitSecond, 0, 1709312400.25, 0, 1709312400.25,
	  "nothing keeps a fraction of a second" },
	{ NSCalendarUnitEra, 1, 1709312400.0, 0, 1709312400.0,
	  "an era is not added" },
	{ NSCalendarUnitYearForWeekOfYear, 1, 1709312400.0, 0, 1740762000.0,
	  "a week-based year" },
	{ NSCalendarUnitDay, 1, 1709969400.0, 0, 1710055800.0,
	  "a day from 02:30 the day before a gap" },
      };

      for (i = 0; i < sizeof(adds) / sizeof(adds[0]); i++)
	{
	  PASS(is([cal dateByAddingUnit: adds[i].unit value: adds[i].value
	    toDate: D(adds[i].date) options: adds[i].options],
	    adds[i].expected),
	    "-dateByAddingUnit:value:toDate:options: %s", adds[i].name);
	}
    }

    PASS(NSEqualRanges([cal minimumRangeOfUnit: NSCalendarUnitDay],
      NSMakeRange(1, 28))
      && NSEqualRanges([cal minimumRangeOfUnit: NSCalendarUnitHour],
      NSMakeRange(0, 24)),
      "-minimumRangeOfUnit:");

    RELEASE(cal);
  END_SET("NSCalendar 10.9 features")
  return 0;
}
