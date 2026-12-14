#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSXMLElement.h>
#import "GNUstepBase/GSConfig.h"

int main()
{
  START_SET("NSXMLElement normalizeAdjacentTextNodes")
#if !GS_USE_LIBXML
    SKIP("library built without libxml2")
#else
  NSXMLElement  *root;
  NSXMLElement  *child;

  root = [[NSXMLElement alloc] initWithName: @"root"];
  [root addChild: [NSXMLNode textWithStringValue: @"a"]];
  [root addChild: [NSXMLNode textWithStringValue: @"b"]];
  [root addChild: [NSXMLNode textWithStringValue: @"c"]];
  PASS_RUNS([root normalizeAdjacentTextNodesPreservingCDATA: NO],
    "normalizing three adjacent text nodes works");
  PASS(1 == [root childCount], "adjacent text nodes are joined");
  PASS_EQUAL([root stringValue], @"abc", "joined text is correct");
  [root release];

  root = [[NSXMLElement alloc] initWithName: @"root"];
  [root addChild: [NSXMLNode textWithStringValue: @"a"]];
  [root addChild: [NSXMLNode textWithStringValue: @"b"]];
  child = [[NSXMLElement alloc] initWithName: @"child"];
  [child addChild: [NSXMLNode textWithStringValue: @"c"]];
  [child addChild: [NSXMLNode textWithStringValue: @"d"]];
  [child addChild: [NSXMLNode textWithStringValue: @"e"]];
  [root addChild: child];
  [child release];
  [root addChild: [NSXMLNode textWithStringValue: @"f"]];
  [root addChild: [NSXMLNode textWithStringValue: @"g"]];
  PASS_RUNS([root normalizeAdjacentTextNodesPreservingCDATA: NO],
    "normalizing runs of text nodes around an element works");
  PASS(3 == [root childCount], "text runs on either side are joined");
  PASS_EQUAL([[root childAtIndex: 0] stringValue], @"ab", "leading run");
  PASS(1 == [child childCount], "nested text nodes are joined");
  PASS_EQUAL([child stringValue], @"cde", "nested run");
  PASS_EQUAL([[root childAtIndex: 2] stringValue], @"fg", "trailing run");
  [root release];
#endif
  END_SET("NSXMLElement normalizeAdjacentTextNodes")
  return 0;
}
