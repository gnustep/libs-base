/*
 * identifiers.m - calendar identifiers and copies of calendars.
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
  START_SET("NSCalendar identifiers")
    NSDateComponents	*c;
    unsigned		i;

    if (!NSCALENDAR_SUPPORTED)
      SKIP("NSCalendar not supported\nThe ICU library was not available when GNUstep-base was built")


    PASS_EQUAL(NSCalendarIdentifierISO8601, @"iso8601",
      "NSCalendarIdentifierISO8601 is ICU's name")
    PASS_EQUAL(NSCalendarIdentifierEthiopicAmeteMihret, @"ethiopic",
      "NSCalendarIdentifierEthiopicAmeteMihret is ICU's name")
    PASS_EQUAL(NSCalendarIdentifierIslamicTabular, @"islamic-tbla",
      "NSCalendarIdentifierIslamicTabular is ICU's name")
    PASS_EQUAL(NSCalendarIdentifierIslamicUmmAlQura, @"islamic-umalqura",
      "NSCalendarIdentifierIslamicUmmAlQura is ICU's name")
    {
      NSString	*known[] = { NSCalendarIdentifierGregorian,
	NSCalendarIdentifierISO8601, NSCalendarIdentifierHebrew,
	NSCalendarIdentifierIslamicUmmAlQura, NSCalendarIdentifierJapanese,
	NSCalendarIdentifierChinese };
      NSCalendar	*iso;

      for (i = 0; i < sizeof(known) / sizeof(known[0]); i++)
	{
	  PASS_EQUAL([[NSCalendar calendarWithIdentifier: known[i]]
	    calendarIdentifier], known[i],
	    "+calendarWithIdentifier: %s", [known[i] UTF8String])
	}
      PASS([NSCalendar calendarWithIdentifier: @"bogus"] == nil,
	"+calendarWithIdentifier: an unknown identifier")
      PASS([NSCalendar calendarWithIdentifier: @"gregory"] == nil,
	"+calendarWithIdentifier: the BCP 47 name is not an identifier")
      iso = [NSCalendar calendarWithIdentifier: NSCalendarIdentifierISO8601];
      PASS([iso firstWeekday] == 2 && [iso minimumDaysInFirstWeek] == 4,
	"the ISO 8601 calendar's weeks start on Monday with four days")
    }

    setup(@"UTC", @"en_US");
    c = YMD(2024, 1, 1, 10, X, X);
    [c setCalendar: cal];
    PASS([c calendar] != cal, "-setCalendar: copies the calendar")
    [cal setTimeZone: [NSTimeZone timeZoneWithName: @"Asia/Tokyo"]];
    PASS([[[c calendar] timeZone]
      isEqual: [NSTimeZone timeZoneWithName: @"UTC"]],
      "a calendar set in components is not changed with the original")
    PASS(AUTORELEASE([cal copy]) != cal,
      "-copy of a calendar is a new calendar")
    [cal setFirstWeekday: 3];
    PASS([AUTORELEASE([cal copy]) firstWeekday] == 3,
      "-copy keeps the first weekday")

    RELEASE(cal);
  END_SET("NSCalendar identifiers")
  return 0;
}
