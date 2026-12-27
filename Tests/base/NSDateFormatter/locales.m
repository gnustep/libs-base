#import <Foundation/NSCalendar.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDateFormatter.h>
#import <Foundation/NSLocale.h>
#import <Foundation/NSTimeZone.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSLOCALE_SUPPORTED	GS_USE_ICU
#else
#define	NSLOCALE_SUPPORTED	1 /* Assume Apple support */
#endif

/* Locale-aware date formatting.
 *
 * NSDateFormatter's style-based output (short/medium/long) is localised
 * through ICU, so the same instant renders differently per locale.  These
 * tests pin the date ordering, separators and month names that ICU
 * provides for a few representative locales, using a fixed instant
 * (1982-06-15 12:34:56 GMT) so the expectations are deterministic.
 *
 * An explicit dateFormat, by contrast, is locale-independent: the pattern
 * is applied verbatim, so the same format string yields the same output in
 * every locale.  Both properties are checked below.
 *
 * Where the output contains a space whose exact code point varies between
 * CLDR versions bundled with different ICU releases (the en_US AM/PM
 * separator), the test accepts any of the characters CLDR has used rather
 * than hard-coding one — see ampmSeparatorIsAccepted.
 */

static NSDateFormatter *
formatterForLocale (NSString *localeId)
{
  NSDateFormatter *fmt;

  fmt = [[[NSDateFormatter alloc] init] autorelease];
  [fmt setLocale: [[[NSLocale alloc] initWithLocaleIdentifier: localeId]
                   autorelease]];
  [fmt setTimeZone: [NSTimeZone timeZoneWithName: @"GMT"]];
  return fmt;
}

/* Whether a character is one of the spaces CLDR has used between an en_US
 * time and its AM/PM marker: a plain space U+0020 (older CLDR) or the
 * narrow no-break space U+202F (newer CLDR).  Built from code points so the
 * test does not depend on the source file's encoding.
 */
static BOOL
ampmSeparatorIsAccepted (unichar c)
{
  return c == 0x0020 || c == 0x202F;
}

int main(void)
{
  NSDateFormatter *fmt;
  NSDate *date;
  NSCalendar *cal;
  NSDateComponents *comps;

  START_SET("NSDateFormatter locales")

    if (!NSLOCALE_SUPPORTED)
      SKIP("NSLocale not supported\nThe ICU library was not available when GNUstep-base was built")

    /* A fixed instant: 1982-06-15 12:34:56 GMT. */
    [NSTimeZone setDefaultTimeZone: [NSTimeZone timeZoneWithName: @"GMT"]];
    cal = [[[NSCalendar alloc]
            initWithCalendarIdentifier: NSCalendarIdentifierGregorian]
           autorelease];
    [cal setTimeZone: [NSTimeZone timeZoneWithName: @"GMT"]];
    comps = [[[NSDateComponents alloc] init] autorelease];
    [comps setYear: 1982];
    [comps setMonth: 6];
    [comps setDay: 15];
    [comps setHour: 12];
    [comps setMinute: 34];
    [comps setSecond: 56];
    date = [cal dateFromComponents: comps];

    /* --- short date style (date only) ---------------------------------- */

    fmt = formatterForLocale(@"en_US");
    [fmt setDateStyle: NSDateFormatterShortStyle];
    [fmt setTimeStyle: NSDateFormatterNoStyle];
    PASS_EQUAL([fmt stringFromDate: date], @"6/15/82",
      "en_US short date is M/d/yy")

    fmt = formatterForLocale(@"en_GB");
    [fmt setDateStyle: NSDateFormatterShortStyle];
    [fmt setTimeStyle: NSDateFormatterNoStyle];
    PASS_EQUAL([fmt stringFromDate: date], @"15/06/1982",
      "en_GB short date is dd/MM/yyyy")

    fmt = formatterForLocale(@"fr_FR");
    [fmt setDateStyle: NSDateFormatterShortStyle];
    [fmt setTimeStyle: NSDateFormatterNoStyle];
    PASS_EQUAL([fmt stringFromDate: date], @"15/06/1982",
      "fr_FR short date is dd/MM/yyyy")

    fmt = formatterForLocale(@"de_DE");
    [fmt setDateStyle: NSDateFormatterShortStyle];
    [fmt setTimeStyle: NSDateFormatterNoStyle];
    PASS_EQUAL([fmt stringFromDate: date], @"15.06.82",
      "de_DE short date is dd.MM.yy")

    /* --- long date style (date only) ----------------------------------- */

    fmt = formatterForLocale(@"en_US");
    [fmt setDateStyle: NSDateFormatterLongStyle];
    [fmt setTimeStyle: NSDateFormatterNoStyle];
    PASS_EQUAL([fmt stringFromDate: date], @"June 15, 1982",
      "en_US long date is 'MMMM d, yyyy'")

    fmt = formatterForLocale(@"en_GB");
    [fmt setDateStyle: NSDateFormatterLongStyle];
    [fmt setTimeStyle: NSDateFormatterNoStyle];
    PASS_EQUAL([fmt stringFromDate: date], @"15 June 1982",
      "en_GB long date is 'd MMMM yyyy'")

    fmt = formatterForLocale(@"fr_FR");
    [fmt setDateStyle: NSDateFormatterLongStyle];
    [fmt setTimeStyle: NSDateFormatterNoStyle];
    PASS_EQUAL([fmt stringFromDate: date], @"15 juin 1982",
      "fr_FR long date is 'd MMMM yyyy' with a French month name")

    fmt = formatterForLocale(@"de_DE");
    [fmt setDateStyle: NSDateFormatterLongStyle];
    [fmt setTimeStyle: NSDateFormatterNoStyle];
    PASS_EQUAL([fmt stringFromDate: date], @"15. Juni 1982",
      "de_DE long date is 'd. MMMM yyyy' with a German month name")

    /* --- short date + time: en_US puts a space before the AM/PM marker --- */

    fmt = formatterForLocale(@"en_US");
    [fmt setDateStyle: NSDateFormatterShortStyle];
    [fmt setTimeStyle: NSDateFormatterShortStyle];
    {
      /* The exact space character CLDR puts between the time and the 'PM'
       * marker varies between ICU versions (U+0020 in older CLDR, U+202F
       * in newer CLDR), so check the stable parts exactly and accept any
       * space character CLDR has used for the separator.
       */
      NSString *s = [fmt stringFromDate: date];
      NSString *prefix = @"6/15/82, 12:34";
      PASS([s length] == [prefix length] + 3
           && 0 == [[s substringToIndex: [prefix length]] compare: prefix]
           && ampmSeparatorIsAccepted([s characterAtIndex: [prefix length]])
           && 0 == [[s substringFromIndex: [prefix length] + 1] compare: @"PM"],
        "en_US short date+time is 'M/d/yy, h:mm<space>PM'")
    }

    /* --- explicit dateFormat is locale-independent --------------------- */

    fmt = formatterForLocale(@"en_US");
    [fmt setDateFormat: @"dd/MM/yyyy HH:mm"];
    PASS_EQUAL([fmt stringFromDate: date], @"15/06/1982 12:34",
      "en_US explicit dateFormat is applied verbatim")

    fmt = formatterForLocale(@"de_DE");
    [fmt setDateFormat: @"dd/MM/yyyy HH:mm"];
    PASS_EQUAL([fmt stringFromDate: date], @"15/06/1982 12:34",
      "de_DE explicit dateFormat matches the en_US output (locale-independent)")

  END_SET("NSDateFormatter locales")

  return 0;
}