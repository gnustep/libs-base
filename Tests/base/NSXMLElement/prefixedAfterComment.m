#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSXMLNode.h>
#import <Foundation/NSXMLDocument.h>
#import <Foundation/NSXMLElement.h>
#import "GNUstepBase/GSConfig.h"

int main()
{
  START_SET("NSXMLElement prefixed sibling after a comment")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSXMLElement          *r;
  NSXMLElement          *head;
  NSXMLElement          *title;
  NSXMLElement          *model;
  NSXMLDocument         *doc;

  /* A prefixed element after a comment and an element, in a tree that
   * joins the one declaring its prefix: each sibling is bound, not only
   * those before the first node that is no element. */
  r = [NSXMLNode elementWithName: @"root"];
  [r addNamespace: [NSXMLNode namespaceWithName: @"a" stringValue: @"urn:a"]];
  head = [NSXMLNode elementWithName: @"head"];
  title = [NSXMLNode elementWithName: @"title"];
  [title setStringValue: @"T"];
  [head addChild: title];
  [head addChild: [NSXMLNode commentWithStringValue: @" c "]];
  model = [NSXMLNode elementWithName: @"a:model"];
  [head addChild: model];
  [r addChild: head];
  PASS_EQUAL([model URI], @"urn:a",
    "the element after the comment is in the root's namespace")
  doc = [[NSXMLDocument alloc] initWithRootElement: r];
  PASS_EQUAL([r XMLString],
    @"<root xmlns:a=\"urn:a\"><head><title>T</title><!-- c -->"
    @"<a:model></a:model></head></root>",
    "it uses the root's declaration")
  [doc release];
  PASS(YES, "the document is freed")
#endif
  END_SET("NSXMLElement prefixed sibling after a comment")
  return 0;
}
