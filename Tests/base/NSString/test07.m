#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSString.h>
#include <limits.h>

/* A subclass with only the primitive methods, to use the NSString code.
 */
@interface	Subclass : NSString
{
  NSString	*_value;
}
@end

@implementation	Subclass
- (unichar) characterAtIndex: (NSUInteger)index
{
  return [_value characterAtIndex: index];
}

- (void) dealloc
{
  [_value release];
  [super dealloc];
}

- (id) initWithString: (NSString*)string
{
  _value = [string copy];
  return self;
}

- (NSUInteger) length
{
  return [_value length];
}
@end

static void
checkLimits(NSString *s, int i, long long ll, const char *kind)
{
  NSInteger	n;

  n = (sizeof(NSInteger) < sizeof(long long)) ? i : ll;
  PASS([s intValue] == i, "intValue of %s %s", kind, [s UTF8String]);
  PASS([s integerValue] == n, "integerValue of %s %s", kind, [s UTF8String]);
  PASS([s longLongValue] == ll, "longLongValue of %s %s", kind,
    [s UTF8String]);
}

int main()
{
  ENTER_POOL
  unichar		u = 0x00a3;	// Pound sign
  NSString		*s;
  double 		d;

  PASS([@"12" intValue] == 12, "simple intValue works");
  PASS([@"-12" intValue] == -12, "negative intValue works");
  PASS([@"+12" intValue] == 12, "positive intValue works");
  PASS([@"1.6" intValue] == 1, "intValue ignores trailing data");
  PASS([@"                                12" intValue] == 12,
    "intValue with leading space works");

  d = [@"1.2" doubleValue];
  PASS(d > 1.199999 && d < 1.200001, "simple doubleValue works");
  PASS([@"1.9" doubleValue] == 90 / 100.0 + 1.0, "precise doubleValue works");
  d = [@"-1.2" doubleValue];
  PASS(d < -1.199999 && d > -1.200001, "negative doubleValue works");
  d = [@"+1.2" doubleValue];
  PASS(d > 1.199999 && d < 1.200001, "positive doubleValue works");
  d = [@"+1.2 x" doubleValue];
  PASS(d > 1.199999 && d < 1.200001, "doubleValue ignores trailing data");
  d = [@"                                1.2" doubleValue];
  PASS(d > 1.199999 && d < 1.200001, "doubleValue with leading space works");

  s = @"50.6468746467461646";
  sscanf([s UTF8String], "%lg", &d);
  PASS(EQ([s doubleValue], d), "50.6468746467461646 -doubleValue OK");

  s = @"50.64687464674616461";
  sscanf([s UTF8String], "%lg", &d);
  PASS(EQ([s doubleValue], d), "50.64687464674616461 -doubleValue OK");

  s = @"0.646874646746164616898211";
  sscanf([s UTF8String], "%lg", &d);
  PASS(EQ([s doubleValue], d), "0.646874646746164616898211 -doubleValue OK");

  s = @"502.646874646746164";
  sscanf([s UTF8String], "%lg", &d);
  PASS(EQ([s doubleValue], d), "502.646874646746164 -doubleValue OK");

  s = @"502.6468746467461646";
  sscanf([s UTF8String], "%lg", &d);
  PASS(EQ([s doubleValue], d), "502.6468746467461646 -doubleValue OK");

  s = [NSString stringWithCharacters: &u length: 1];
  PASS_EQUAL(s, @"£", "UTF-8 string literal matches 16bit unicode string");

  checkLimits(@"99999999999999999999", INT_MAX, LLONG_MAX, "literal");
  checkLimits(@"-99999999999999999999", INT_MIN, LLONG_MIN, "literal");
  checkLimits([NSString stringWithUTF8String: "99999999999999999999"],
    INT_MAX, LLONG_MAX, "8bit");
  checkLimits([NSString stringWithUTF8String: "-99999999999999999999"],
    INT_MIN, LLONG_MIN, "8bit");
  checkLimits([NSString stringWithFormat: @"99999999999999999999%C", u],
    INT_MAX, LLONG_MAX, "unicode");
  checkLimits([NSString stringWithFormat: @"-99999999999999999999%C", u],
    INT_MIN, LLONG_MIN, "unicode");
  checkLimits([NSMutableString stringWithString: @" +99999999999999999999"],
    INT_MAX, LLONG_MAX, "mutable");
  checkLimits([Subclass stringWithString: @"99999999999999999999"],
    INT_MAX, LLONG_MAX, "subclass");
  checkLimits([Subclass stringWithString: @" -99999999999999999999"],
    INT_MIN, LLONG_MIN, "subclass");
  checkLimits([NSString stringWithUTF8String: "3000000000"],
    INT_MAX, 3000000000LL, "just too large for int");
  checkLimits([NSString stringWithUTF8String: "-000000000000000000000123"],
    -123, -123, "with many leading zeros");

  LEAVE_POOL
  return 0;
}
