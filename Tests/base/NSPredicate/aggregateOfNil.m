#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSValue.h>
#import "ObjectTesting.h"

static BOOL
eval(NSString *format, id object)
{
  return [[NSPredicate predicateWithFormat: format]
	   evaluateWithObject: object];
}

int
main(int argc, char **argv)
{
  START_SET("ANY, ALL and NONE of nil")
  NSDictionary	*noOwner;
  NSDictionary	*noVehicles;
  NSDictionary	*withOwner;
  NSArray	*people;

  noOwner = [NSDictionary dictionary];
  noVehicles = [NSDictionary dictionaryWithObject: [NSDictionary dictionary]
					   forKey: @"owner"];
  withOwner = [NSDictionary dictionaryWithObject:
    [NSDictionary dictionaryWithObject:
      [NSArray arrayWithObject:
	[NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 10]
				    forKey: @"odometer"]]
				forKey: @"vehicles"]
					  forKey: @"owner"];

  PASS(!eval(@"ANY owner.vehicles.odometer > 5", noOwner),
       "ANY through a nil to-one is false");
  PASS(eval(@"ALL owner.vehicles.odometer > 5", noOwner),
       "ALL through a nil to-one is true");
  PASS(eval(@"NONE owner.vehicles.odometer > 5", noOwner),
       "NONE through a nil to-one is true");
  PASS(!eval(@"ANY owner.vehicles.odometer == nil", noOwner),
       "ANY ... == nil through a nil to-one is false");
  PASS(!eval(@"ANY owner.vehicles.odometer > 5", noVehicles),
       "ANY of a nil to-many is false");
  PASS(eval(@"ALL owner.vehicles.odometer > 5", noVehicles),
       "ALL of a nil to-many is true");
  PASS(eval(@"NONE owner.vehicles.odometer > 5", noVehicles),
       "NONE of a nil to-many is true");
  PASS(!eval(@"ANY vehicles == nil", noOwner),
       "ANY of a missing key is false");
  PASS(eval(@"ANY owner.vehicles.odometer > 5", withOwner),
       "ANY of a collection is still evaluated");

  people = [NSArray arrayWithObjects: noOwner, noVehicles, withOwner, nil];
  PASS_EQUAL([people filteredArrayUsingPredicate:
    [NSPredicate predicateWithFormat: @"ANY owner.vehicles.odometer > 5"]],
    [NSArray arrayWithObject: withOwner],
    "filtering keeps only the object whose collection matches");

  PASS_EXCEPTION(eval(@"ANY odometer > 5",
    [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 10]
				forKey: @"odometer"]),
    NSInvalidArgumentException,
    "ANY of a value that is not a collection still raises");

  END_SET("ANY, ALL and NONE of nil")

  return 0;
}
