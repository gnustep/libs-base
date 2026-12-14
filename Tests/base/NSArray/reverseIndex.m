#import "Testing.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSIndexSet.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

/* Searching with NSEnumerationReverse passes and returns the indexes of the
 * objects in the array, not the iteration count.
 */

int main()
{
  START_SET("NSArray reverse search indexes")
# ifndef __has_feature
# define __has_feature(x) 0
# endif
# if __has_feature(blocks)
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSArray		*array;
  NSMutableArray	*passedIndexes;
  NSIndexSet		*set;
  NSUInteger		index;
  NSMutableIndexSet	*expected;
  NSArray		*expectedIndexes;

  array = [NSArray arrayWithObjects: @"a", @"b", @"a", @"c", nil];
  passedIndexes = [NSMutableArray array];

  index = [array indexOfObjectWithOptions: NSEnumerationReverse
			      passingTest: ^BOOL(id obj, NSUInteger idx, BOOL *stop)
    {
      [passedIndexes addObject: [NSNumber numberWithUnsignedInteger: idx]];
      return [obj isEqual: @"a"];
    }];
  PASS(index == 2, "reverse search returns the index of the last match");
  expectedIndexes = [NSArray arrayWithObjects:
    [NSNumber numberWithUnsignedInteger: 3],
    [NSNumber numberWithUnsignedInteger: 2], nil];
  PASS_EQUAL(passedIndexes, expectedIndexes,
    "reverse search passes the indexes of the objects, last first");

  index = [array indexOfObjectWithOptions: NSEnumerationReverse
			      passingTest: ^BOOL(id obj, NSUInteger idx, BOOL *stop)
    {
      return [obj isEqual: @"x"];
    }];
  PASS(index == NSNotFound, "reverse search without a match returns NSNotFound");

  expected = [NSMutableIndexSet indexSet];
  [expected addIndex: 0];
  [expected addIndex: 2];

  set = [array indexesOfObjectsWithOptions: NSEnumerationReverse
			       passingTest: ^BOOL(id obj, NSUInteger idx, BOOL *stop)
    {
      return [obj isEqual: @"a"];
    }];
  PASS_EQUAL(set, expected,
    "reverse search for indexes returns the indexes of the matches");

  set = [array indexesOfObjectsWithOptions:
    NSEnumerationReverse | NSEnumerationConcurrent
			       passingTest: ^BOOL(id obj, NSUInteger idx, BOOL *stop)
    {
      return [obj isEqual: @"a"];
    }];
  PASS_EQUAL(set, expected,
    "concurrent reverse search for indexes returns the indexes of the matches");

  [arp release]; arp = nil;
# else
  SKIP("No Blocks support in the compiler.")
# endif
  END_SET("NSArray reverse search indexes")
  return 0;
}
