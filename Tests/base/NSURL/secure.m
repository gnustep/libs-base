#include <Foundation/NSAutoreleasePool.h>
#include <Foundation/NSKeyedArchiver.h>
#include <Foundation/NSSet.h>
#include <Foundation/NSString.h>
#include <Foundation/NSURL.h>
#include "Testing.h"

int main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSURL *base = [NSURL URLWithString: @"http://example.com/dir/"];
  NSURL *url = [NSURL URLWithString: @"page.html" relativeToURL: base];
  NSData *coded;
  NSError *error = nil;
  id decoded;

  PASS([NSURL supportsSecureCoding], "NSURL supports secure coding");
  PASS([NSURL conformsToProtocol: @protocol(NSSecureCoding)],
       "NSURL conforms to NSSecureCoding");

  coded = [NSKeyedArchiver archivedDataWithRootObject: base
                                requiringSecureCoding: YES
                                                error: &error];
  PASS(coded != nil && error == nil, "a URL is archived with secure coding");
  decoded = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSURL class]
                                              fromData: coded
                                                 error: &error];
  PASS_EQUAL(decoded, base, "a URL is unarchived with secure coding");

  coded = [NSKeyedArchiver archivedDataWithRootObject: url
                                requiringSecureCoding: YES
                                                error: &error];
  decoded = [NSKeyedUnarchiver unarchivedObjectOfClass: [NSURL class]
                                              fromData: coded
                                                 error: &error];
  PASS_EQUAL(decoded, url,
             "a relative URL is unarchived with secure coding");
  PASS_EQUAL([decoded baseURL], base, "and keeps its base");
  PASS_EQUAL([decoded relativeString], @"page.html",
             "and its relative part");

  [arp release];
  return 0;
}
