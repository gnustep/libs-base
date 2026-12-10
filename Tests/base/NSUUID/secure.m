#include <Foundation/NSAutoreleasePool.h>
#include <Foundation/NSDictionary.h>
#include <Foundation/NSKeyedArchiver.h>
#include <Foundation/NSSet.h>
#include <Foundation/NSString.h>
#include <Foundation/NSUUID.h>
#include "Testing.h"

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSUUID *uuid = [NSUUID UUID];
  NSDictionary *key = [NSDictionary dictionaryWithObject: uuid forKey: @"id"];
  NSData *coded;
  NSSet *classes;
  NSError *error = nil;
  id decoded;

  PASS([NSUUID supportsSecureCoding], "NSUUID supports secure coding");
  PASS([NSUUID conformsToProtocol: @protocol(NSSecureCoding)],
       "NSUUID conforms to NSSecureCoding");

  coded = [NSKeyedArchiver archivedDataWithRootObject: uuid
                                requiringSecureCoding: YES
                                                error: &error];
  PASS(coded != nil && error == nil, "a UUID is archived with secure coding");

  decoded = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSUUID class]
                                              fromData: coded
                                                 error: &error];
  PASS_EQUAL(decoded, uuid, "a UUID is unarchived with secure coding");

  coded = [NSKeyedArchiver archivedDataWithRootObject: key
                                requiringSecureCoding: NO
                                                error: &error];
  classes = [NSSet setWithObjects: [NSDictionary class], [NSString class],
    [NSUUID class], nil];
  decoded = [NSKeyedUnarchiver unarchivedObjectOfClasses: classes
                                                fromData: coded
                                                   error: &error];
  PASS_EQUAL(decoded, key, "a dictionary of a UUID is unarchived with secure coding");

  [arp release];
  return 0;
}
