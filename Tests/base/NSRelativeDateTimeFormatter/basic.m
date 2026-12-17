#import <Foundation/Foundation.h>
#import "Testing.h"

#include <math.h>

static NSDate *
dateInCalendar(NSCalendar *calendar, NSInteger year, NSInteger month,
  NSInteger day, NSInteger hour)
{
  NSDateComponents *components = [[NSDateComponents alloc] init];
  NSDate *date;

  [components setYear: year];
  [components setMonth: month];
  [components setDay: day];
  [components setHour: hour];
  date = [calendar dateFromComponents: components];
  RELEASE(components);
  return date;
}

int main(void)
{
  NSRelativeDateTimeFormatter *formatter;
  NSRelativeDateTimeFormatter *copy;
  NSRelativeDateTimeFormatter *decoded;
  NSDateComponents *components;
  NSCalendar *calendar;
  NSDate *reference;
  NSDate *date;
  NSData *data;
  id object = @"unchanged";
  NSString *error = nil;
  NSString *str;

  START_SET("NSRelativeDateTimeFormatter")
  formatter = [[NSRelativeDateTimeFormatter alloc] init];
  components = [[NSDateComponents alloc] init];
  calendar = [[NSCalendar alloc]
    initWithCalendarIdentifier: NSGregorianCalendar];
  [calendar setTimeZone: [NSTimeZone timeZoneForSecondsFromGMT: 0]];

  PASS([formatter dateTimeStyle] == NSRelativeDateTimeFormatterStyleNumeric,
    "defaults to numeric dates")
  PASS([formatter unitsStyle] == NSRelativeDateTimeFormatterUnitsStyleFull,
    "defaults to full units")
  PASS([formatter formattingContext] == NSFormattingContextUnknown,
    "defaults to unknown context")
  PASS([formatter calendar] != nil && [formatter locale] != nil,
    "default calendar and locale are available")
  [formatter setCalendar: calendar];
  [formatter setLocale: [NSLocale localeWithLocaleIdentifier: @"en_US"]];
  [calendar setTimeZone: [NSTimeZone timeZoneForSecondsFromGMT: 3600]];
  PASS_EQUAL([[formatter calendar] timeZone],
    [NSTimeZone timeZoneForSecondsFromGMT: 0],
    "changing the supplied calendar does not change the formatter")
  [calendar setTimeZone: [NSTimeZone timeZoneForSecondsFromGMT: 0]];
  PASS([formatter stringForObjectValue: @"not a date"] == nil,
    "non-date objects are rejected")
  PASS([formatter stringForObjectValue: nil] == nil,
    "nil objects are rejected")
  PASS(![formatter getObjectValue: &object forString: @"yesterday"
    errorDescription: &error] && object == nil && error != nil,
    "parsing fails with an explanation")
  PASS(![formatter getObjectValue: NULL forString: @"yesterday"
    errorDescription: NULL], "parsing permits null output pointers")

  testHopeful = YES;
  PASS([formatter localizedStringFromTimeInterval: 1] == nil,
    "formatting is unavailable without ICU 57 or later")
  testHopeful = NO;

  if (testPassed)
    {
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"", "empty components produce no phrase")
      [components setWeekOfYear: 3];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"", "unsupported components are ignored")
      [components setHour: 0];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"in 0 hours", "explicit zero retains its unit")
      [components setMinute: 60];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"in 60 minutes", "component quantities are not normalized")
      [components setDay: 1];
      [components setHour: -24];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"in 1 day", "largest nonzero component wins without cancellation")
      [components setWeekOfMonth: -2];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"2 weeks ago", "week of month is supported")
      [components setYear: 2];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"in 2 years", "year is the largest supported unit")
      RELEASE(components);
      components = [[NSDateComponents alloc] init];
      [components setDay: -1];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"1 day ago", "numeric past date")
      [formatter setDateTimeStyle: NSRelativeDateTimeFormatterStyleNamed];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"yesterday", "named past date")
      [components setDay: 0];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"today", "named zero day")
      [components setDay: 1];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"tomorrow", "named future date")
      PASS_EQUAL([formatter localizedStringFromTimeInterval: 0],
	@"now", "zero interval has a name")
      [formatter setFormattingContext: NSFormattingContextBeginningOfSentence];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"Tomorrow", "sentence context capitalizes the phrase")
      [formatter setFormattingContext: NSFormattingContextMiddleOfSentence];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"tomorrow", "middle of sentence preserves lower case")
      [formatter setLocale: [NSLocale localeWithLocaleIdentifier: @"fr_FR"]];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"demain", "named date is localized into French")
      [formatter setLocale: [NSLocale localeWithLocaleIdentifier: @"de_DE"]];
      [components setDay: -2];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"vorgestern", "German has a name for two days ago")
      [formatter setLocale: [NSLocale localeWithLocaleIdentifier: @"en_US"]];
      [formatter setDateTimeStyle: NSRelativeDateTimeFormatterStyleNumeric];
      [formatter setUnitsStyle: NSRelativeDateTimeFormatterUnitsStyleSpellOut];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"two days ago", "spell-out style uses words for quantities")
      [components setDay: NSDateComponentUndefined];
      [components setMonth: -2];
      [formatter setUnitsStyle: NSRelativeDateTimeFormatterUnitsStyleShort];
      PASS_EQUAL([formatter localizedStringFromDateComponents: components],
	@"2 mo. ago", "short style abbreviates units")
      [formatter
	setUnitsStyle: NSRelativeDateTimeFormatterUnitsStyleAbbreviated];
      str = [formatter localizedStringFromDateComponents: components];
      PASS(([str hasPrefix: @"2"] && [str hasSuffix: @"ago"]
	&& [str length] < [@"2 months ago" length]),
	"abbreviated style uses narrow ICU units")
      [formatter setUnitsStyle: NSRelativeDateTimeFormatterUnitsStyleFull];

      reference = dateInCalendar(calendar, 2024, 1, 15, 12);
      date = [reference dateByAddingTimeInterval: -720];
      PASS_EQUAL([formatter localizedStringForDate:
	date relativeToDate: reference],
	@"12 minutes ago", "dates are compared to the supplied reference")
      PASS_EQUAL([formatter localizedStringFromTimeInterval: -120],
	@"2 minutes ago", "negative intervals describe the past")
      PASS_EQUAL([formatter localizedStringFromTimeInterval: 120],
	@"in 2 minutes", "positive intervals describe the future")
      PASS_EQUAL([formatter localizedStringFromTimeInterval: 0.4],
	@"in 0 seconds", "fractional intervals round to seconds")
      PASS_EQUAL([formatter localizedStringFromTimeInterval: 1.6],
	@"in 2 seconds", "fractional seconds round upwards")
      PASS_EQUAL([formatter localizedStringFromTimeInterval: 3590],
	@"in 60 minutes", "rounding retains the largest complete unit")
      date = [reference dateByAddingTimeInterval: 40 * 3600];
      PASS_EQUAL([formatter localizedStringForDate: date
	relativeToDate: reference],
	@"in 2 days", "numeric days round the calendar remainder")
      date = dateInCalendar(calendar, 2024, 2, 15, 12);
      PASS_EQUAL([formatter localizedStringForDate: date
	relativeToDate: reference],
	@"in 1 month", "months use the calendar")
      reference = dateInCalendar(calendar, 2024, 2, 29, 12);
      date = dateInCalendar(calendar, 2025, 2, 28, 12);
      PASS_EQUAL([formatter localizedStringForDate: date
	relativeToDate: reference],
	@"in 1 year", "leap day to next year uses calendar arithmetic")

      [calendar setTimeZone:
	[NSTimeZone timeZoneWithName: @"America/New_York"]];
      [formatter setCalendar: calendar];
      reference = dateInCalendar(calendar, 2024, 3, 9, 12);
      date = dateInCalendar(calendar, 2024, 3, 10, 12);
      PASS_EQUAL([formatter localizedStringForDate: date
	relativeToDate: reference],
	@"in 1 day", "a spring daylight-saving day is still one day")
      reference = dateInCalendar(calendar, 2024, 11, 2, 12);
      date = dateInCalendar(calendar, 2024, 11, 3, 12);
      PASS_EQUAL([formatter localizedStringForDate: date
	relativeToDate: reference],
	@"in 1 day", "an autumn daylight-saving day is still one day")
      PASS_EQUAL([formatter localizedStringForDate: reference
	relativeToDate: date],
	@"1 day ago", "calendar differences work in reverse")
      [formatter setDateTimeStyle: NSRelativeDateTimeFormatterStyleNamed];
      PASS_EQUAL([formatter localizedStringForDate: date
	relativeToDate: reference],
	@"tomorrow", "named date follows the calendar across daylight saving")
      PASS_EQUAL([formatter stringForObjectValue: [NSDate date]],
	@"now", "object formatting accepts dates relative to now")
      PASS([formatter localizedStringFromTimeInterval: NAN] == nil,
	"NaN interval is rejected")
      PASS([formatter localizedStringFromTimeInterval: INFINITY] == nil,
	"infinite interval is rejected")
    }

  [formatter setDateTimeStyle: NSRelativeDateTimeFormatterStyleNamed];
  [formatter setUnitsStyle: NSRelativeDateTimeFormatterUnitsStyleSpellOut];
  [formatter setFormattingContext: NSFormattingContextBeginningOfSentence];
  copy = [formatter copy];
  PASS(copy != formatter && [copy dateTimeStyle] == [formatter dateTimeStyle]
    && [copy unitsStyle] == [formatter unitsStyle]
    && [copy formattingContext] == [formatter formattingContext],
    "copy preserves formatter settings")
  PASS_EQUAL([copy locale], [formatter locale], "copy preserves locale")
  PASS_EQUAL([[copy calendar] timeZone], [[formatter calendar] timeZone],
    "copy preserves calendar time zone")
  [copy setLocale: [NSLocale localeWithLocaleIdentifier: @"de_DE"]];
  PASS(![[copy locale] isEqual: [formatter locale]],
    "changing a copy does not change the original")
  RELEASE(copy);

  data = [NSKeyedArchiver archivedDataWithRootObject: formatter];
  decoded = [NSKeyedUnarchiver unarchiveObjectWithData: data];
  PASS([decoded dateTimeStyle] == [formatter dateTimeStyle]
    && [decoded unitsStyle] == [formatter unitsStyle]
    && [decoded formattingContext] == [formatter formattingContext],
    "keyed archive preserves settings")
  PASS_EQUAL([decoded locale], [formatter locale],
    "keyed archive preserves locale")
  PASS_EQUAL([[decoded calendar] timeZone], [[formatter calendar] timeZone],
    "keyed archive preserves calendar")
  data = [NSArchiver archivedDataWithRootObject: formatter];
  decoded = [NSUnarchiver unarchiveObjectWithData: data];
  PASS([decoded dateTimeStyle] == [formatter dateTimeStyle]
    && [decoded unitsStyle] == [formatter unitsStyle]
    && [decoded formattingContext] == [formatter formattingContext],
    "unkeyed archive preserves settings")
  PASS_EQUAL([decoded locale], [formatter locale],
    "unkeyed archive preserves locale")
  PASS_EQUAL([[decoded calendar] timeZone], [[formatter calendar] timeZone],
    "unkeyed archive preserves calendar")
  [formatter setLocale: nil];
  [formatter setCalendar: nil];
  PASS_EQUAL([formatter locale], [NSLocale autoupdatingCurrentLocale],
    "nil restores default locale")
  PASS_EQUAL([formatter calendar], [NSCalendar autoupdatingCurrentCalendar],
    "nil restores default calendar")
  RELEASE(calendar);
  RELEASE(components);
  RELEASE(formatter);
  END_SET("NSRelativeDateTimeFormatter")
  return 0;
}
