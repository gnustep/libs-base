#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *text = @"<R xmlns:a=\"urn:x\" xmlns:c=\"urn:c\"><a:T a:k=\"v\"><a:N/><c:M/></a:T></R>";
  NSXMLDocument *doc;
  NSXMLElement *root;
  NSXMLElement *t;
  NSXMLElement *n;
  NSXMLElement *m;
  NSUInteger i;

  doc = [[[NSXMLDocument alloc] initWithXMLString: text options: 0 error: NULL] autorelease];
  root = [doc rootElement];
  t = (NSXMLElement *)[root childAtIndex: 0];
  n = (NSXMLElement *)[t childAtIndex: 0];
  m = (NSXMLElement *)[t childAtIndex: 1];

  [root setNamespaces: [NSArray arrayWithObject:
    [NSXMLNode namespaceWithName: @"a" stringValue: @"urn:x"]]];
  /* What the old declarations took is soon taken again. */
  for (i = 0; i < 8; i++)
    {
      [t addNamespace: [NSXMLNode namespaceWithName:
        [NSString stringWithFormat: @"b%lu", (unsigned long)i]
        stringValue: [NSString stringWithFormat: @"urn:%lu", (unsigned long)i]]];
    }

  PASS_EQUAL([t URI], @"urn:x",
    "an element keeps its namespace when its declaration is set again")
  PASS_EQUAL([n URI], @"urn:x", "and so does one below it")
  PASS_EQUAL([[t attributeForName: @"a:k"] URI], @"urn:x", "and so does an attribute")
  PASS_EQUAL([t name], @"a:T", "and the element keeps its prefix")
  PASS_EQUAL([m URI], @"urn:c",
    "an element keeps its namespace when its declaration is set away")
  PASS_EQUAL([m name], @"c:M", "and its prefix")
  PASS_EQUAL([[root namespaces] count], (NSUInteger)1, "the element declares what it was set to")

  [m detach];
  PASS_EQUAL([m URI], @"urn:c", "it keeps its namespace when it is then taken out")

  [arp release];
  return 0;
}
