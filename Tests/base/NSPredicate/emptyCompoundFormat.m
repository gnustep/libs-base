#import "Testing.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSCompoundPredicate.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSString.h>

/* What macOS 15 writes for a compound predicate with no parts: what holds
 * for anything, an AND of nothing, and what holds for nothing, an OR.
 */
int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSPredicate		*none;
  NSPredicate		*all;
  NSPredicate		*b;

  START_SET("NSCompoundPredicate with no parts")

  all = [NSCompoundPredicate andPredicateWithSubpredicates: [NSArray array]];
  none = [NSCompoundPredicate orPredicateWithSubpredicates: [NSArray array]];
  b = [NSPredicate predicateWithFormat: @"b < 3"];

  PASS_EQUAL([all predicateFormat], @"TRUEPREDICATE",
    "an AND of nothing is written TRUEPREDICATE")
  PASS_EQUAL([none predicateFormat], @"FALSEPREDICATE",
    "an OR of nothing is written FALSEPREDICATE")
  PASS([all evaluateWithObject: nil], "an AND of nothing holds")
  PASS(![none evaluateWithObject: nil], "an OR of nothing does not")
  PASS([[NSPredicate predicateWithFormat: [all predicateFormat]]
    evaluateWithObject: nil], "what is written for it reads back")
  PASS(![[NSPredicate predicateWithFormat: [none predicateFormat]]
    evaluateWithObject: nil], "and so does the OR's")
  PASS_EQUAL([[NSCompoundPredicate andPredicateWithSubpredicates:
    ([NSArray arrayWithObjects: b, none, nil])] predicateFormat],
    @"b < 3 AND (FALSEPREDICATE)",
    "an OR of nothing within an AND is written in parentheses")

  END_SET("NSCompoundPredicate with no parts")

  [arp release];
  return 0;
}
