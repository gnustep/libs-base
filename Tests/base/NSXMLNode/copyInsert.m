#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  ENTER_POOL
  NSString *text = @"<a:R xmlns:a=\"urn:x\"><a:T id=\"1\"><a:N>n</a:N><a:M/></a:T></a:R>";
  NSXMLDocument *doc;
  NSXMLElement *t;
  NSXMLElement *replacement;
  NSEnumerator *e;
  NSXMLNode *node;

  doc = [[[NSXMLDocument alloc] initWithXMLString: text options: 0 error: NULL] autorelease];
  t = (NSXMLElement *)[[doc rootElement] childAtIndex: 0];
  replacement = [[[NSXMLElement alloc] initWithName: @"a:U" URI: @"urn:x"] autorelease];
  e = [[t attributes] objectEnumerator];
  while ((node = [e nextObject]) != nil)
    {
      [replacement addAttribute: [[node copy] autorelease]];
    }
  e = [[t children] objectEnumerator];
  while ((node = [e nextObject]) != nil)
    {
      [replacement addChild: [[node copy] autorelease]];
    }
  [[doc rootElement] insertChild: replacement atIndex: [t index]];
  [t detach];
  PASS_EQUAL([[doc rootElement] XMLString],
    @"<a:R xmlns:a=\"urn:x\"><a:U id=\"1\"><a:N>n</a:N><a:M></a:M></a:U></a:R>",
    "copies of a parsed element's attributes and children move into another element and the document")
  PASS_EQUAL([t XMLString], @"<a:T id=\"1\"><a:N>n</a:N><a:M></a:M></a:T>",
    "the element copied from keeps what it had")

  LEAVE_POOL
  return 0;
}
