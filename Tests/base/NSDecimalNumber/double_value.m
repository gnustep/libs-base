#import <Foundation/Foundation.h>
#import "ObjectTesting.h"

static double
doubleOf(NSString *s)
{
  return [[NSDecimalNumber decimalNumberWithString: s] doubleValue];
}

int main(void)
{
  START_SET("a decimal with a fraction")
    PASS(doubleOf(@"123456.79") == 123456.79, "123456.79")
    PASS(doubleOf(@"0.3") == 0.3, "0.3")
    PASS(doubleOf(@"-2.675") == -2.675, "-2.675")
    PASS(doubleOf(@"0.1") == 0.1, "0.1")
    PASS(doubleOf(@"1e-5") == 1e-5, "1e-5")
    PASS(doubleOf(@"123.456") == 123.45599999999999, "123.456")
  END_SET("a decimal with a fraction")

  START_SET("a decimal of more digits than a double holds")
    PASS(doubleOf(@"9007199254740993") == 9007199254740992.0,
      "9007199254740993")
    PASS(doubleOf(@"47659349267761308890697041e11") == 4.7659349267761306e+36,
      "47659349267761308890697041e11")
    PASS(doubleOf(@"993656528050660939495e-4") == 99365652805066080.0,
      "993656528050660939495e-4")
    PASS(doubleOf(@"948822968049706371192733218e-12") == 948822968049706.25,
      "948822968049706371192733218e-12")
  END_SET("a decimal of more digits than a double holds")

  START_SET("no number")
    PASS(isnan([[NSDecimalNumber notANumber] doubleValue]), "NaN")
  END_SET("no number")

  return 0;
}
