/* A string constant in a predicate's format is always a quoted literal, as
   on macOS ("name == \"Ada\""): the format of a predicate has to read back
   as the same predicate, and a bare word reads back as a key path.
*/
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSComparisonPredicate.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSExpression.h>
#import <Foundation/NSPredicate.h>
#import <Foundation/NSString.h>
#import "ObjectTesting.h"

static NSPredicate *
equalTo(NSString *constant)
{
  return [NSComparisonPredicate
    predicateWithLeftExpression: [NSExpression expressionForKeyPath: @"name"]
                rightExpression: [NSExpression expressionForConstantValue: constant]
                       modifier: NSDirectPredicateModifier
                           type: NSEqualToPredicateOperatorType
                        options: 0];
}

static BOOL
readsBack(NSPredicate *p, NSString *name)
{
  NSPredicate *q = [NSPredicate predicateWithFormat: [p predicateFormat]];
  NSDictionary *object = [NSDictionary dictionaryWithObject: name forKey: @"name"];

  return [q evaluateWithObject: object] == [p evaluateWithObject: object]
    && [q evaluateWithObject: object];
}

int
main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSComparisonPredicate *q;

  PASS_EQUAL([equalTo(@"Ada") predicateFormat], @"name = \"Ada\"",
             "a one-word string constant is quoted");
  PASS_EQUAL([[NSPredicate predicateWithFormat: @"name == 'Ada'"] predicateFormat],
             @"name = \"Ada\"", "and so is one read from a format");
  q = (NSComparisonPredicate *)[NSPredicate predicateWithFormat:
    [equalTo(@"Ada") predicateFormat]];
  PASS([q isKindOfClass: [NSComparisonPredicate class]]
    && [[q rightExpression] expressionType] == NSConstantValueExpressionType,
       "the format reads back with the string a constant, not a key path");
  PASS(readsBack(equalTo(@"Ada"), @"Ada"), "a word survives its format");
  PASS(readsBack(equalTo(@"Ada Lovelace"), @"Ada Lovelace"),
       "a string with a space survives its format");
  PASS_EQUAL([equalTo(@"say \"hi\"") predicateFormat], @"name = \"say \\\"hi\\\"\"",
             "a quote in a string constant is escaped");
  PASS_EQUAL([equalTo(@"a\\b") predicateFormat], @"name = \"a\\\\b\"",
             "and so is a backslash");
  PASS(readsBack(equalTo(@"SELF"), @"SELF"),
       "a string that is a reserved word survives its format");
  PASS_EQUAL([equalTo(@"") predicateFormat], @"name = \"\"",
             "an empty string constant is a pair of quotes");

  [arp release];
  return 0;
}
