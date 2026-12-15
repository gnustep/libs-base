#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *text = @"<R xmlns:a=\"urn:x\"><a:T a:k=\"v\"><a:N/></a:T></R>";
  NSXMLDocument *doc;
  NSXMLElement *root;
  NSXMLElement *t;
  NSXMLElement *n;
  NSUInteger i;

  doc = [[[NSXMLDocument alloc] initWithXMLString: text options: 0 error: NULL] autorelease];
  root = [doc rootElement];
  t = (NSXMLElement *)[root childAtIndex: 0];
  n = (NSXMLElement *)[t childAtIndex: 0];

  [root removeNamespaceForPrefix: @"a"];
  /* What the declaration took is soon taken again. */
  for (i = 0; i < 8; i++)
    {
      [root addNamespace: [NSXMLNode namespaceWithName:
        [NSString stringWithFormat: @"b%lu", (unsigned long)i]
        stringValue: [NSString stringWithFormat: @"urn:%lu", (unsigned long)i]]];
    }

  PASS_EQUAL([t URI], @"urn:x",
    "an element keeps its namespace when its declaration is taken away")
  PASS_EQUAL([n URI], @"urn:x", "and so does one below it")
  PASS_EQUAL([[t attributeForName: @"a:k"] URI], @"urn:x", "and so does an attribute")
  PASS_EQUAL([t name], @"a:T", "and the element keeps its prefix")

  [t detach];
  PASS_EQUAL([t URI], @"urn:x", "it keeps its namespace when it is then taken out")
  [root addNamespace: [NSXMLNode namespaceWithName: @"a" stringValue: @"urn:x"]];
  [root addChild: t];
  PASS_EQUAL([t XMLString], @"<a:T a:k=\"v\"><a:N></a:N></a:T>",
    "put back where its namespace is declared, it declares nothing")

  [arp release];
  return 0;
}
