#import <Foundation/Foundation.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSLOCALE_SUPPORTED	GS_USE_ICU
#else
#define	NSLOCALE_SUPPORTED	1 /* Assume Apple support */
#endif

/* Locale-aware number formatting under the 10_4 (ICU) behavior.
 *
 * The 10_0 behavior ignores the locale entirely and always renders
 * US-style separators, so locale sensitivity is a property of the 10_4
 * path only.  These tests pin the separators, grouping and decimal
 * separator localisation that ICU provides for a few representative
 * locales.
 *
 * Note: a default NSNumberFormatter has maximumFractionDigits == 0 (see
 * -init), so the decimal-style tests below use an integer value to avoid
 * depending on that default; the format-string tests set the fraction
 * digit count explicitly via the format.
 *
 * The French grouping separator is a space character, but *which* space
 * depends on the CLDR version bundled with the platform's ICU: CLDR 34
 * (2018) changed it from no-break space U+00A0 to narrow no-break space
 * U+202F.  Rather than hard-code one code point, the tests below accept
 * either (see frGroupingIsAccepted) and build the expected grouped output
 * from the formatter's own -groupingSeparator, so they pass on old and new
 * ICU alike.
 */

static NSNumberFormatter *
formatterForLocale (NSString *localeId)
{
  NSNumberFormatter *fmt;

  fmt = [[[NSNumberFormatter alloc] init] autorelease];
  [fmt setFormatterBehavior: NSNumberFormatterBehavior10_4];
  [fmt setLocale: [[[NSLocale alloc] initWithLocaleIdentifier: localeId]
                   autorelease]];
  return fmt;
}

/* Whether a string is one of the space characters CLDR has used as the
 * French grouping separator: U+00A0 (before CLDR 34) or U+202F (CLDR 34
 * and later).  Built from code points so the test does not depend on the
 * source file's encoding.
 */
static BOOL
frGroupingIsAccepted (NSString *s)
{
  const unichar nbsp[1]   = { 0x00A0 };
  const unichar nnbsp[1]  = { 0x202F };

  if (nil == s || 1 != [s length])
    {
      return NO;
    }
  return 0 == [s compare: [NSString stringWithCharacters: nbsp
                                                   length: 1]]
      || 0 == [s compare: [NSString stringWithCharacters: nnbsp
                                                   length: 1]];
}

int main()
{
  NSNumberFormatter *fmt;
  NSNumber *num;

  START_SET("NSNumberFormatter locales")

    if (!NSLOCALE_SUPPORTED)
      SKIP("NSLocale not supported\nThe ICU library was not available when GNUstep-base was built")

    [NSNumberFormatter
      setDefaultFormatterBehavior: NSNumberFormatterBehavior10_4];

    /* --- separator properties per locale ------------------------------- */

    fmt = formatterForLocale(@"en_US");
    [fmt setNumberStyle: NSNumberFormatterDecimalStyle];
    PASS_EQUAL([fmt decimalSeparator], @".",
      "en_US decimal separator is '.'")
    PASS_EQUAL([fmt groupingSeparator], @",",
      "en_US grouping separator is ','")

    fmt = formatterForLocale(@"fr_FR");
    [fmt setNumberStyle: NSNumberFormatterDecimalStyle];
    PASS_EQUAL([fmt decimalSeparator], @",",
      "fr_FR decimal separator is ','")
    /* The French grouping separator is a space character; CLDR 34 changed
     * it from U+00A0 to U+202F, so accept either (see above).
     */
    PASS(frGroupingIsAccepted([fmt groupingSeparator]),
      "fr_FR grouping separator is a space (U+00A0 or U+202F)")

    fmt = formatterForLocale(@"de_DE");
    [fmt setNumberStyle: NSNumberFormatterDecimalStyle];
    PASS_EQUAL([fmt decimalSeparator], @",",
      "de_DE decimal separator is ','")
    PASS_EQUAL([fmt groupingSeparator], @".",
      "de_DE grouping separator is '.'")

    /* --- decimal-style grouping of an integer -------------------------- */

    num = [[[NSNumber alloc] initWithInt: 1234] autorelease];

    fmt = formatterForLocale(@"en_US");
    [fmt setNumberStyle: NSNumberFormatterDecimalStyle];
    PASS_EQUAL([fmt stringForObjectValue: num], @"1,234",
      "en_US groups thousands with ','")

    fmt = formatterForLocale(@"fr_FR");
    [fmt setNumberStyle: NSNumberFormatterDecimalStyle];
    {
      /* Build the expected output from the formatter's own grouping
       * separator so the test does not depend on the CLDR version. */
      NSString *expected
        = [NSString stringWithFormat: @"1%@234", [fmt groupingSeparator]];
      PASS_EQUAL([fmt stringForObjectValue: num], expected,
        "fr_FR groups thousands with its grouping separator")
    }

    fmt = formatterForLocale(@"de_DE");
    [fmt setNumberStyle: NSNumberFormatterDecimalStyle];
    PASS_EQUAL([fmt stringForObjectValue: num], @"1.234",
      "de_DE groups thousands with '.'")

    /* --- format strings localise the decimal separator ----------------- */

    num = [[[NSNumber alloc] initWithDouble: 1234.5] autorelease];

    fmt = formatterForLocale(@"en_US");
    [fmt setFormat: @"0.00"];
    PASS_EQUAL([fmt stringForObjectValue: num], @"1234.50",
      "en_US '0.00' uses '.' as the decimal separator")

    fmt = formatterForLocale(@"fr_FR");
    [fmt setFormat: @"0.00"];
    PASS_EQUAL([fmt stringForObjectValue: num], @"1234,50",
      "fr_FR '0.00' uses ',' as the decimal separator")

    fmt = formatterForLocale(@"de_DE");
    [fmt setFormat: @"0.00"];
    PASS_EQUAL([fmt stringForObjectValue: num], @"1234,50",
      "de_DE '0.00' uses ',' as the decimal separator")

    /* --- format strings group with the locale's separator -------------- */

    fmt = formatterForLocale(@"en_US");
    [fmt setFormat: @"#,##0.00"];
    PASS_EQUAL([fmt stringForObjectValue: num], @"1,234.50",
      "en_US '#,##0.00' groups with ',' and uses '.'")

    fmt = formatterForLocale(@"fr_FR");
    [fmt setFormat: @"#,##0.00"];
    {
      NSString *expected
        = [NSString stringWithFormat: @"1%@234,50", [fmt groupingSeparator]];
      PASS_EQUAL([fmt stringForObjectValue: num], expected,
        "fr_FR '#,##0.00' groups with its grouping separator and uses ','")
    }

    fmt = formatterForLocale(@"de_DE");
    [fmt setFormat: @"#,##0.00"];
    PASS_EQUAL([fmt stringForObjectValue: num], @"1.234,50",
      "de_DE '#,##0.00' groups with '.' and uses ','")

  END_SET("NSNumberFormatter locales")

  return 0;
}