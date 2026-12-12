#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSXMLElement.h>
#import "GNUstepBase/GSConfig.h"

int main()
{
  START_SET("NSXMLElement setAttributesWithDictionary:")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSXMLElement      *element;

  element = [[NSXMLElement alloc] initWithName: @"bind"];
  [element addAttribute: [NSXMLNode attributeWithName: @"old"
                                          stringValue: @"gone"]];
  PASS_RUNS(([element setAttributesWithDictionary:
    [NSDictionary dictionaryWithObjectsAndKeys:
      @"colour", @"ref", @"true()", @"required", nil]]),
    "attributes are set from a dictionary of strings");
  PASS_EQUAL([[element attributeForName: @"ref"] stringValue], @"colour",
    "an attribute has the dictionary's string as its value");
  PASS_EQUAL([[element attributeForName: @"required"] stringValue], @"true()",
    "each of the dictionary's attributes is set");
  PASS([element attributeForName: @"old"] == nil,
    "the attributes the element had are removed");
  PASS_RUNS(([element setAttributesAsDictionary:
    [NSDictionary dictionaryWithObject: @"seats" forKey: @"ref"]]),
    "setAttributesAsDictionary: takes strings too");
  PASS_EQUAL([[element attributeForName: @"ref"] stringValue], @"seats",
    "its string is the attribute's value");
  RELEASE(element);
  [arp release];
#endif
  END_SET("NSXMLElement setAttributesWithDictionary:")
  return 0;
}
