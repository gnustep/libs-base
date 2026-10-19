#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSValue.h>
#import "ObjectTesting.h"

@interface Ranked : NSObject
@end
@implementation Ranked
- (NSComparisonResult) compare: (id)other
{
  return NSOrderedDescending;
}
@end

static BOOL
eval(NSString *format, id left)
{
  NSDictionary	*object = nil;

  if (left != nil)
    {
      object = [NSDictionary dictionaryWithObject: left forKey: @"l"];
    }
  return [[NSPredicate predicateWithFormat: format]
	   evaluateWithObject: object];
}

int
main(int argc, char **argv)
{
  START_SET("Ordering a value that has no compare:")
  NSNumber	*ten = [NSNumber numberWithInt: 10];
  NSArray	*lefts;
  NSArray	*formats;
  NSUInteger	i;
  NSUInteger	j;

  lefts = [NSArray arrayWithObjects:
    [NSArray arrayWithObject: ten],
    [NSSet setWithObject: ten],
    [NSDictionary dictionaryWithObject: ten forKey: @"k"],
    [[NSObject new] autorelease],
    [NSValue valueWithRange: NSMakeRange(1, 2)],
    nil];
  formats = [NSArray arrayWithObjects:
    @"l < 5", @"l <= 5", @"l > 5", @"l >= 5", @"l > 'b'",
    @"l BETWEEN {1, 20}", nil];

  for (i = 0; i < [lefts count]; i++)
    {
      id	left = [lefts objectAtIndex: i];

      for (j = 0; j < [formats count]; j++)
	{
	  NSString	*format = [formats objectAtIndex: j];

	  PASS_EXCEPTION(eval(format, left), NSInvalidArgumentException,
	    "%s with l %s raises",
	    [format UTF8String], [NSStringFromClass([left class]) UTF8String]);
	}
    }

  PASS(eval(@"l > 5", ten), "a number is still ordered");
  PASS(eval(@"l > 'a'", @"b"), "a string is still ordered");
  PASS(eval(@"l > 5", [[Ranked new] autorelease]),
       "a class with its own compare: is still ordered by it");
  PASS(!eval(@"l > 5", nil), "nil is still not greater than a number");
  PASS(eval(@"l <= nil", nil), "nil is still less than or equal to nil");
  PASS(!eval(@"l == 5", [NSArray arrayWithObject: ten]),
       "equality of a collection does not raise");

  END_SET("Ordering a value that has no compare:")

  return 0;
}
