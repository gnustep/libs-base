#import <Foundation/Foundation.h>
#import "Testing.h"

static BOOL
roundTrips(double value, NSPropertyListFormat format)
{
  NSArray	*list = [NSArray arrayWithObject: [NSNumber numberWithDouble: value]];
  NSData	*data;
  NSArray	*back;

  data = [NSPropertyListSerialization dataWithPropertyList: list
    format: format options: 0 error: NULL];
  back = [NSPropertyListSerialization propertyListWithData: data
    options: 0 format: NULL error: NULL];
  return [[back objectAtIndex: 0] doubleValue] == value;
}

static NSString *
xmlOf(id value)
{
  NSData	*data;
  NSString	*text;
  NSRange	r;

  data = [NSPropertyListSerialization
    dataWithPropertyList: [NSArray arrayWithObject: value]
    format: NSPropertyListXMLFormat_v1_0 options: 0 error: NULL];
  text = AUTORELEASE([[NSString alloc] initWithData: data
    encoding: NSUTF8StringEncoding]);
  r = [text rangeOfString: @"<real>"];
  if (r.location == NSNotFound)
    {
      return text;
    }
  text = [text substringFromIndex: NSMaxRange(r)];
  return [text substringToIndex: [text rangeOfString: @"</real>"].location];
}

int main(void)
{
  START_SET("NSPropertyList real precision")
  double	values[] = { 1.2345678901234567, 0.1, 0.30000000000000004,
    2.2250738585072014e-308, 1.7976931348623157e308, 1e23, -0.05 };
  unsigned	i;

  for (i = 0; i < sizeof(values) / sizeof(*values); i++)
    {
      PASS(roundTrips(values[i], NSPropertyListXMLFormat_v1_0),
        "%.17g comes back from XML", values[i])
      PASS(roundTrips(values[i], NSPropertyListGNUstepFormat),
        "%.17g comes back from the GNUstep format", values[i])
    }
  PASS_EQUAL(xmlOf([NSNumber numberWithDouble: 0.1]),
    @"0.10000000000000001", "a real is written as Apple writes it")
  PASS_EQUAL(xmlOf([NSNumber numberWithDouble: -7]), @"-7",
    "a whole real is written without a fraction")
  PASS_EQUAL(xmlOf([NSDecimalNumber decimalNumberWithString: @"0.1"]),
    @"0.1", "a decimal number is written as it is")
  END_SET("NSPropertyList real precision")
  return 0;
}
