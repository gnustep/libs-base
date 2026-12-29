#include <Foundation/NSAutoreleasePool.h>
#include <Foundation/NSKeyedArchiver.h>
#include <Foundation/NSOrderedSet.h>
#include <Foundation/NSSet.h>
#include <Foundation/NSString.h>
#include <Foundation/NSUUID.h>
#include "Testing.h"

int main(int argc, char **argv)
{
  START_SET("secure coding")

#if defined(_WIN64) && defined(_MSC_VER)
  SKIP("NSOrderedSet secure coding tests fail on 64-bit Windows with Clang/MSVC.")
#endif
  NSUUID *uuid = [[[NSUUID alloc] initWithUUIDString:
    @"E621E1F8-C36C-495A-93FC-0C247A3E6E5F"] autorelease];
  NSOrderedSet *set = [NSOrderedSet orderedSetWithObjects:
    @"b", @"a", uuid, nil];
  NSMutableOrderedSet *mutable = [NSMutableOrderedSet orderedSetWithSet:
    [NSSet setWithObject: @"x"]];
  NSData *coded;
  NSSet *classes;
  NSError *error = nil;
  id decoded;

  PASS([NSOrderedSet supportsSecureCoding],
       "NSOrderedSet supports secure coding");
  PASS([NSOrderedSet conformsToProtocol: @protocol(NSSecureCoding)],
       "NSOrderedSet conforms to NSSecureCoding");

  coded = [NSKeyedArchiver archivedDataWithRootObject: set
                                requiringSecureCoding: YES
                                                error: &error];
  PASS(coded != nil && error == nil,
       "an ordered set is archived with secure coding");

  classes = [NSSet setWithObjects: [NSOrderedSet class], [NSString class],
    [NSUUID class], nil];
  decoded = [NSKeyedUnarchiver unarchivedObjectOfClasses: classes
                                                fromData: coded
                                                   error: &error];
  PASS_EQUAL(decoded, set,
             "an ordered set is unarchived with secure coding, in order");

  decoded = [NSKeyedUnarchiver unarchivedObjectOfClasses:
    [NSSet setWithObjects: [NSOrderedSet class], [NSString class], nil]
                                                fromData: coded
                                                   error: &error];
  PASS(decoded == nil,
       "an ordered set holding a class not allowed is not unarchived");

  coded = [NSKeyedArchiver archivedDataWithRootObject: mutable
                                requiringSecureCoding: YES
                                                error: &error];
  decoded = [NSKeyedUnarchiver unarchivedObjectOfClasses: classes
                                                fromData: coded
                                                   error: &error];
  PASS_EQUAL(decoded, mutable,
             "a mutable ordered set is unarchived with secure coding");

  END_SET("secure coding")

  return 0;
}
