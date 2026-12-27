#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

static NSString *
quotient(NSString *l, NSString *r)
{
  NSDecimalNumber	*a = [NSDecimalNumber decimalNumberWithString: l];
  NSDecimalNumber	*b = [NSDecimalNumber decimalNumberWithString: r];

  return [[a decimalNumberByDividingBy: b] stringValue];
}

int main(void)
{
  START_SET("a quotient keeps NSDecimalMaxDigit digits")
    PASS_EQUAL(quotient(@"1", @"3"),
      @"0.33333333333333333333333333333333333333", "1 / 3")
    PASS_EQUAL(quotient(@"2", @"3"),
      @"0.66666666666666666666666666666666666666", "2 / 3")
    PASS_EQUAL(quotient(@"-2", @"3"),
      @"-0.66666666666666666666666666666666666666", "-2 / 3")
    PASS_EQUAL(quotient(@"10", @"3"),
      @"3.3333333333333333333333333333333333333", "10 / 3")
    PASS_EQUAL(quotient(@"1", @"7"),
      @"0.14285714285714285714285714285714285714", "1 / 7")
    PASS_EQUAL(quotient(@"100", @"7"),
      @"14.285714285714285714285714285714285714", "100 / 7")
    PASS_EQUAL(quotient(@"1", @"300"),
      @"0.0033333333333333333333333333333333333333", "1 / 300")
  END_SET("a quotient keeps NSDecimalMaxDigit digits")

  START_SET("a quotient that ends is whole")
    PASS_EQUAL(quotient(@"1", @"8"), @"0.125", "1 / 8")
    PASS_EQUAL(quotient(@"7", @"7"), @"1", "7 / 7")
    PASS_EQUAL(quotient(@"12", @"3"), @"4", "12 / 3")
    PASS_EQUAL(quotient(@"12345678901234567890", @"3"),
      @"4115226300411522630", "12345678901234567890 / 3")
  END_SET("a quotient that ends is whole")

  START_SET("only a quotient cut off loses precision")
    NSDecimal	one, three, twelve, r;

    NSDecimalFromString(&one, @"1", nil);
    NSDecimalFromString(&three, @"3", nil);
    NSDecimalFromString(&twelve, @"12", nil);
    PASS(NSDecimalDivide(&r, &one, &three, NSRoundPlain)
      == NSCalculationLossOfPrecision, "1 / 3 loses precision")
    PASS(NSDecimalDivide(&r, &twelve, &three, NSRoundPlain)
      == NSCalculationNoError, "12 / 3 does not")
  END_SET("only a quotient cut off loses precision")

  return 0;
}
