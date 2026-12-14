#import <Foundation/Foundation.h>
#import "Testing.h"

#if	defined(GS_USE_ICU)
#define	NSLOCALE_SUPPORTED	GS_USE_ICU
#else
#define	NSLOCALE_SUPPORTED	1 /* Assume Apple support */
#endif

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSNumberFormatter	*fmt;
  id			num;
  NSString		*error;

  START_SET("NSNumberFormatter generatesDecimalNumbers")
    if (!NSLOCALE_SUPPORTED)
      SKIP("NSLocale not supported\nThe ICU library was not available when GNUstep-base was built")

    fmt = [[[NSNumberFormatter alloc] init] autorelease];
    [fmt setFormatterBehavior: NSNumberFormatterBehavior10_4];
    [fmt setLocale: [[[NSLocale alloc] initWithLocaleIdentifier: @"en_US"]
      autorelease]];
    [fmt setNumberStyle: NSNumberFormatterDecimalStyle];
    [fmt setGeneratesDecimalNumbers: YES];

    num = nil;
    PASS([fmt getObjectValue: &num forString: @"12345" errorDescription: 0],
      "an integer is parsed")
    PASS([num isKindOfClass: [NSDecimalNumber class]],
      "the integer is parsed as a decimal number")
    PASS_EQUAL(num, [NSDecimalNumber decimalNumberWithString: @"12345"],
      "the integer has its value")

    num = nil;
    PASS([fmt getObjectValue: &num forString: @"40.5" errorDescription: 0],
      "a fraction is parsed")
    PASS([num isKindOfClass: [NSDecimalNumber class]],
      "the fraction is parsed as a decimal number")
    PASS_EQUAL(num, [NSDecimalNumber decimalNumberWithString: @"40.5"],
      "the fraction has its value")

    num = nil;
    PASS([fmt getObjectValue: &num forString: @"1,234.25" errorDescription: 0],
      "a number with a grouping separator is parsed")
    PASS_EQUAL(num, [NSDecimalNumber decimalNumberWithString: @"1234.25"],
      "the grouped number has its value")

    num = nil;
    error = nil;
    PASS([fmt getObjectValue: &num forString: @"abc" errorDescription: &error]
      == NO, "text that is not a number is refused")
    PASS(error != nil, "the refusal is described")
  END_SET("NSNumberFormatter generatesDecimalNumbers")

  [arp release];
  return 0;
}
