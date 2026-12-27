#import <Foundation/Foundation.h>
#import "Testing.h"

int main(void)
{
  START_SET("NSDecimalNumber from a double")
  NSDecimalNumberHandler	*cents;
  NSDecimalNumber		*n;
  NSDecimal			d;

  PASS_EQUAL([[NSDecimalNumber numberWithDouble: 123456.789] stringValue],
    @"123456.789", "a double's digits are kept")
  n = AUTORELEASE([[NSDecimalNumber alloc] initWithDouble: 1.2345678901234567]);
  PASS_EQUAL([n stringValue], @"1.234567890123457",
    "a double keeps sixteen significant digits")
  d = [[NSNumber numberWithDouble: 123456.789] decimalValue];
  PASS_EQUAL(NSDecimalString(&d, nil), @"123456.789",
    "an NSNumber's -decimalValue keeps them")
  d = [[NSNumber numberWithDouble: 0.1] decimalValue];
  PASS_EQUAL(NSDecimalString(&d, nil), @"0.1",
    "0.1 is 0.1, not its binary expansion")
  PASS_EQUAL([[NSDecimalNumber numberWithDouble: 1e21] stringValue],
    @"1000000000000000000000", "a large double is whole")
  cents = [NSDecimalNumberHandler decimalNumberHandlerWithRoundingMode:
    NSRoundPlain scale: 2 raiseOnExactness: NO raiseOnOverflow: NO
    raiseOnUnderflow: NO raiseOnDivideByZero: NO];
  n = AUTORELEASE([[NSDecimalNumber alloc] initWithDouble: 123456.789]);
  PASS_EQUAL([[n decimalNumberByRoundingAccordingToBehavior: cents]
    stringValue], @"123456.79", "rounded to cents, not to 123457")
  END_SET("NSDecimalNumber from a double")
  return 0;
}
