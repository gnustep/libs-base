/* A locale names a currency, and says its symbol, in its own language. */
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSLocale.h>
#import "ObjectTesting.h"

#if	defined(GS_USE_ICU)
#define	NSLOCALE_SUPPORTED	GS_USE_ICU
#else
#define	NSLOCALE_SUPPORTED	1 /* Assume Apple support */
#endif

int main(void)
{
  START_SET("NSLocale currency names")

  NSLocale	*english;
  NSLocale	*french;

  if (!NSLOCALE_SUPPORTED)
    SKIP("NSLocale not supported\nThe ICU library was not available when GNUstep-base was built")

  english = AUTORELEASE([[NSLocale alloc] initWithLocaleIdentifier: @"en_US"]);
  french = AUTORELEASE([[NSLocale alloc] initWithLocaleIdentifier: @"fr_FR"]);
  PASS_EQUAL(([english displayNameForKey: NSLocaleCurrencyCode value: @"JPY"]),
    @"Japanese Yen", "en_US names JPY")
  PASS_EQUAL(([english displayNameForKey: NSLocaleCurrencyCode value: @"EUR"]),
    @"Euro", "en_US names EUR")
  PASS_EQUAL(([french displayNameForKey: NSLocaleCurrencyCode value: @"USD"]),
    @"dollar des États-Unis", "fr_FR names USD in French")
  PASS_EQUAL(([english displayNameForKey: NSLocaleCurrencySymbol value: @"USD"]),
    @"$", "en_US says the symbol of USD")

  PASS([english displayNameForKey: NSLocaleCurrencyCode value: @"XYZ"] == nil,
    "no currency is named by a code of none")

  END_SET("NSLocale currency names")
  return 0;
}
