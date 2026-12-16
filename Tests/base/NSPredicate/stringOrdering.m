#import "ObjectTesting.h"
#import "Foundation/NSAutoreleasePool.h"
#import "Foundation/NSDictionary.h"
#import "Foundation/NSPredicate.h"
#import "Foundation/NSString.h"

static BOOL
eval(NSString *format, id object)
{
  return [[NSPredicate predicateWithFormat: format] evaluateWithObject: object];
}

/* Without an option, strings are ordered as -compare: orders them, where
 * a precomposed é is an e and an accent: before f, and the same as its
 * decomposed form.  With [c] or [d] they are compared literally, as
 * before.  Equality stays -isEqual:.
 */
int main(void)
{
  START_SET("string ordering")
  NSDictionary	*summer;

  summer = [NSDictionary dictionaryWithObject: @"été"
				       forKey: @"name"];

  PASS(eval(@"name < 'f'", summer), "< orders a precomposed letter as -compare: does");
  PASS(eval(@"name <= 'f'", summer), "<= orders a precomposed letter as -compare: does");
  PASS(!eval(@"name > 'f'", summer), "> orders a precomposed letter as -compare: does");
  PASS(!eval(@"name >= 'f'", summer), ">= orders a precomposed letter as -compare: does");
  PASS(eval(@"name > 'ez'", summer), "> still orders the letter after its base's run");
  PASS(eval(@"name BETWEEN {'e', 'f'}", summer), "BETWEEN orders as -compare: does");

  PASS(eval(@"name <= 'été'", summer), "<= has a decomposed form the same");
  PASS(eval(@"name >= 'été'", summer), ">= has a decomposed form the same");
  PASS(!eval(@"name < 'été'", summer), "< has a decomposed form not less");
  PASS(!eval(@"name == 'été'", summer), "== is still -isEqual:");

  PASS(!eval(@"name <[c] 'F'", summer), "<[c] still compares literally");
  PASS(eval(@"name <[d] 'f'", summer), "<[d] still ignores the accent");

  END_SET("string ordering")
  return 0;
}
