#import <Foundation/Foundation.h>
#import "Testing.h"

/* Observed objects with value semantics: every instance is equal to every
 * other one and all share a hash.  Registering observers for keys with
 * dependencies must neither compare observed objects with -isEqual:, which
 * can be arbitrarily expensive, nor mix up the dependency graphs of distinct
 * but equal objects.
 */

static NSUInteger	equalityChecks = 0;

@interface Valued : NSObject
{
  NSInteger	number;
}
- (NSInteger) number;
- (void) setNumber: (NSInteger)n;
- (NSInteger) offset;
- (NSInteger) doubled;
- (NSInteger) quadrupled;
@end

@implementation Valued

+ (NSSet*) keyPathsForValuesAffectingDoubled
{
  return [NSSet setWithObjects: @"number", @"offset", nil];
}

+ (NSSet*) keyPathsForValuesAffectingQuadrupled
{
  return [NSSet setWithObjects: @"doubled", @"number", nil];
}

- (NSInteger) number
{
  return number;
}

- (void) setNumber: (NSInteger)n
{
  number = n;
}

- (NSInteger) offset
{
  return 0;
}

- (NSInteger) doubled
{
  return number * 2 + [self offset];
}

- (NSInteger) quadrupled
{
  return [self doubled] * 2;
}

- (NSUInteger) hash
{
  return 0;
}

- (BOOL) isEqual: (id)other
{
  equalityChecks++;
  return [other isKindOfClass: [Valued class]];
}

@end

@interface Counter : NSObject
{
@public
  id		expected;
  NSUInteger	matching;
  NSUInteger	other;
}
@end

@implementation Counter

- (void) observeValueForKeyPath: (NSString*)keyPath
		       ofObject: (id)object
			 change: (NSDictionary*)change
			context: (void*)context
{
  if (object == expected)
    {
      matching++;
    }
  else
    {
      other++;
    }
}

@end

int
main(int argc, char *argv[])
{
  ENTER_POOL
  Valued	*a = AUTORELEASE([Valued new]);
  Valued	*b = AUTORELEASE([Valued new]);
  Counter	*obs = AUTORELEASE([Counter new]);

  PASS([a isEqual: b] && a != b, "the objects are distinct but equal")

  equalityChecks = 0;
  [a addObserver: obs forKeyPath: @"quadrupled" options: 0 context: NULL];
  [b addObserver: obs forKeyPath: @"quadrupled" options: 0 context: NULL];
  PASS(0 == equalityChecks,
    "adding observers does not compare observed objects with -isEqual:")

  obs->expected = a;
  [a setNumber: 1];
  PASS(obs->matching > 0, "observer is notified of a change of the first object")
  PASS(0 == obs->other, "a change of the first object notifies only for it")

  obs->expected = b;
  obs->matching = 0;
  [b setNumber: 2];
  PASS(obs->matching > 0, "observer is notified of a change of the second object")
  PASS(0 == obs->other, "a change of the second object notifies only for it")

  equalityChecks = 0;
  [a removeObserver: obs forKeyPath: @"quadrupled" context: NULL];
  [b removeObserver: obs forKeyPath: @"quadrupled" context: NULL];
  PASS(0 == equalityChecks,
    "removing observers does not compare observed objects with -isEqual:")

  LEAVE_POOL
  return 0;
}
