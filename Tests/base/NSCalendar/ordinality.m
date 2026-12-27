/*
 * ordinality.m - the ordinality of one unit in another.
 *
 * Every expected value is what macOS 15 returns for the same call, with the
 * same calendar (Gregorian, first weekday Sunday, one day in the first
 * week) and time zone.  New York skipped 02:00-03:00 on
 * 2024-03-10 and repeated 01:00-02:00 on 2024-11-03.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSCALENDAR_SUPPORTED	GS_USE_ICU
#else
#define	NSCALENDAR_SUPPORTED	1 /* Assume Apple support */
#endif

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

typedef struct {
  NSCalendarUnit	smaller;
  NSCalendarUnit	larger;
  NSUInteger		ordinality;
} Ordinality;

/* For Friday 2024-03-15 10:45:30 EDT. */
static Ordinality	ordinalities[] = {
  { NSCalendarUnitDay, NSCalendarUnitMonth, 15 },
  { NSCalendarUnitDay, NSCalendarUnitYear, 75 },
  { NSCalendarUnitDay, NSCalendarUnitWeekOfYear, 6 },
  { NSCalendarUnitDay, NSCalendarUnitWeekOfMonth, 6 },
  { NSCalendarUnitWeekday, NSCalendarUnitWeekOfYear, 6 },
  { NSCalendarUnitWeekday, NSCalendarUnitMonth, 3 },
  { NSCalendarUnitWeekdayOrdinal, NSCalendarUnitMonth, 3 },
  { NSCalendarUnitHour, NSCalendarUnitDay, 11 },
  { NSCalendarUnitHour, NSCalendarUnitYear, 1787 },
  { NSCalendarUnitHour, NSCalendarUnitWeekOfYear, 131 },
  { NSCalendarUnitMinute, NSCalendarUnitHour, 46 },
  { NSCalendarUnitSecond, NSCalendarUnitMinute, 31 },
  { NSCalendarUnitMonth, NSCalendarUnitYear, 3 },
  { NSCalendarUnitMonth, NSCalendarUnitQuarter, 3 },
  { NSCalendarUnitQuarter, NSCalendarUnitYear, 1 },
  { NSCalendarUnitWeekOfYear, NSCalendarUnitYear, 11 },
  { NSCalendarUnitWeekOfMonth, NSCalendarUnitMonth, 3 },
  { NSCalendarUnitYear, NSCalendarUnitEra, 2024 },
  { NSCalendarUnitDay, NSCalendarUnitDay, NSNotFound },
  { NSCalendarUnitYear, NSCalendarUnitMonth, NSNotFound },
  { NSCalendarUnitWeekOfYear, NSCalendarUnitMonth, NSNotFound },
};

int main()
{
  START_SET("NSCalendar ordinality")
    NSDate		*d;
    unsigned		i;

    if (!NSCALENDAR_SUPPORTED)
      SKIP("NSCalendar not supported\nThe ICU library was not available when GNUstep-base was built")


    setup(@"America/New_York", @"en_US");
    d = D(1710513930.0);	/* Friday 2024-03-15 10:45:30 EDT */
    for (i = 0; i < sizeof(ordinalities) / sizeof(ordinalities[0]); i++)
      {
	PASS([cal ordinalityOfUnit: ordinalities[i].smaller
			    inUnit: ordinalities[i].larger
			   forDate: d] == ordinalities[i].ordinality,
	  "-ordinalityOfUnit:inUnit:forDate: %lx in %lx",
	  (unsigned long)ordinalities[i].smaller,
	  (unsigned long)ordinalities[i].larger);
      }
    PASS([cal ordinalityOfUnit: NSCalendarUnitHour inUnit: NSCalendarUnitDay
      forDate: D(1710055800.0)] == 4,
      "-ordinalityOfUnit:inUnit:forDate: 03:30 after a gap is in hour 4");
    PASS([cal ordinalityOfUnit: NSCalendarUnitHour inUnit: NSCalendarUnitDay
      forDate: D(1730615400.0)] == 2,
      "-ordinalityOfUnit:inUnit:forDate: the second 01:30 is in hour 2");

    RELEASE(cal);
  END_SET("NSCalendar ordinality")
  return 0;
}
