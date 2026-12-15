#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *text = @"<a:R xmlns:a=\"urn:x\"><a:T a:k=\"v\"><a:N>n</a:N></a:T><b:S xmlns:b=\"urn:y\"/></a:R>";
  NSXMLDocument *doc;
  NSXMLElement *t;
  NSXMLElement *p;
  NSXMLElement *q;
  NSXMLElement *copy;

  doc = [[[NSXMLDocument alloc] initWithXMLString: text options: 0 error: NULL] autorelease];
  t = (NSXMLElement *)[[doc rootElement] childAtIndex: 0];

  /* Built while out of the tree, from parts taken out of it. */
  p = [[[NSXMLElement alloc] initWithName: @"a:P" URI: @"urn:x"] autorelease];
  [t addChild: p];
  q = [[[NSXMLElement alloc] initWithName: @"a:Q" URI: @"urn:x"] autorelease];
  [p addChild: q];
  [p detach];
  [q detach];
  [p addChild: q];
  [t addChild: p];
  PASS_EQUAL([p XMLString], @"<a:P><a:Q></a:Q></a:P>",
    "an element put into a detached one declares nothing when they are put back")
  PASS_EQUAL([q URI], @"urn:x", "and it is still in its namespace")

  /* Taken out, it still knows its namespaces. */
  [t detach];
  PASS_EQUAL([[t attributeForName: @"a:k"] stringValue], @"v",
    "a detached element finds its attribute by its prefixed name")
  [[doc rootElement] insertChild: t atIndex: 0];

  /* A copy does not declare what was declared above the original. */
  copy = [[t copy] autorelease];
  PASS_EQUAL([copy XMLString], @"<a:T a:k=\"v\"><a:N>n</a:N><a:P><a:Q></a:Q></a:P></a:T>",
    "a copy declares no namespace declared above the original")
  PASS_EQUAL([copy URI], @"urn:x", "a copy is in the original's namespace")
  copy = [[[[doc rootElement] childAtIndex: 1] copy] autorelease];
  PASS_EQUAL([copy XMLString], @"<b:S xmlns:b=\"urn:y\"></b:S>",
    "a copy keeps the original's own declaration")

  [arp release]; arp = nil;
  return 0;
}
