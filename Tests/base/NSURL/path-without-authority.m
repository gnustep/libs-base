#import "ObjectTesting.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>

int main()
{
  START_SET("NSURL <scheme>:/<path>, a path with no authority")

  NSURL	*url = [NSURL URLWithString: @"example:/dir/b.txt?x=1#top"];
  NSURL	*root = [NSURL URLWithString: @"example:/"];
  NSURL	*dir = [NSURL URLWithString: @"example:/a/b/"];
  NSURL	*opaque = [NSURL URLWithString: @"example:dir/b"];
  NSURL	*u;

  PASS_EQUAL([url absoluteString], @"example:/dir/b.txt?x=1#top",
    "the string is kept as it is")
  PASS_EQUAL([url scheme], @"example", "it has its scheme")
  PASS([url host] == nil, "it has no host")
  PASS_EQUAL([url path], @"/dir/b.txt", "it has its path")
  PASS_EQUAL([url relativePath], @"/dir/b.txt", "its relative path is its path")
  PASS_EQUAL([url lastPathComponent], @"b.txt", "its last path component")
  PASS_EQUAL([url pathExtension], @"txt", "its path extension")
  PASS_EQUAL([url pathComponents],
    ([NSArray arrayWithObjects: @"/", @"dir", @"b.txt", nil]),
    "its path components")
  PASS_EQUAL([url query], @"x=1", "its query")
  PASS_EQUAL([url fragment], @"top", "its fragment")
  PASS_EQUAL([url resourceSpecifier], @"/dir/b.txt?x=1#top",
    "its resource specifier starts with the path's slash")
  PASS([url isEqual: [NSURL URLWithString: @"example:/dir/b.txt?x=1#top"]],
    "it is equal to another of the same string")

  PASS_EQUAL([root path], @"/", "the root's path is /")
  PASS_EQUAL([root resourceSpecifier], @"/", "the root's resource specifier is /")
  PASS_EQUAL([dir path], @"/a/b", "a trailing slash is not in the path")
  PASS_EQUAL([dir lastPathComponent], @"b", "nor in the last path component")

  u = [[NSURL URLWithString: @"example:/dir/b"]
    URLByAppendingPathComponent: @"d"];
  PASS_EQUAL([u absoluteString], @"example:/dir/b/d",
    "a path component appended, still with no authority")
  u = [[NSURL URLWithString: @"example:/dir/b"]
    URLByAppendingPathExtension: @"txt"];
  PASS_EQUAL([u absoluteString], @"example:/dir/b.txt",
    "a path extension appended, still with no authority")
  u = [[NSURL URLWithString: @"example:/dir/b"]
    URLByDeletingLastPathComponent];
  PASS_EQUAL([u path], @"/dir", "the last path component deleted")

  u = [NSURL URLWithString: @"c" relativeToURL:
    [NSURL URLWithString: @"example:/dir/b"]];
  PASS_EQUAL([u path], @"/dir/c", "a relative path resolved against it")
  PASS_EQUAL([u absoluteString], @"example:///dir/c",
    "resolved, it is written with an empty authority, as on macOS")

  PASS([opaque path] == nil, "an opaque URL (no slash) has no path")
  PASS_EQUAL([opaque resourceSpecifier], @"dir/b",
    "an opaque URL's resource specifier is all after the scheme")
  PASS([[NSURL URLWithString: @"mailto:a@b.c"] path] == nil,
    "mailto: has no path")

  END_SET("NSURL <scheme>:/<path>, a path with no authority")
  return 0;
}
