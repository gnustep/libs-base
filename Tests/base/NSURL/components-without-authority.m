#import "ObjectTesting.h"
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>

int main()
{
  START_SET("NSURLComponents <scheme>:/<path>, a path with no authority")

  NSString		*s = @"example:/dir/b.txt?x=1#top";
  NSURL			*url = [NSURL URLWithString: s];
  NSURLComponents	*c;

  c = [NSURLComponents componentsWithString: s];
  PASS_EQUAL([c scheme], @"example", "from a string: its scheme")
  PASS([c host] == nil, "from a string: no host")
  PASS_EQUAL([c path], @"/dir/b.txt", "from a string: the URL's path")
  PASS_EQUAL([c query], @"x=1", "from a string: its query")
  PASS_EQUAL([c fragment], @"top", "from a string: its fragment")
  PASS_EQUAL([c string], s, "from a string: its string is the URL's, with no //")
  PASS_EQUAL([[c URL] absoluteString], s, "from a string: its URL is the same URL")
  PASS_EQUAL([[c URL] path], @"/dir/b.txt", "from a string: its URL has the path")

  c = [NSURLComponents componentsWithURL: url resolvingAgainstBaseURL: NO];
  PASS_EQUAL([c path], [url path], "from the URL: the URL's path")
  PASS_EQUAL([c string], s, "from the URL: its string is the URL's")
  PASS([[c URL] isEqual: url], "from the URL: its URL is equal to the URL")

  [c setPath: @"/dir/c d.txt"];
  PASS_EQUAL([c percentEncodedPath], @"/dir/c%20d.txt",
    "a path set: percent-encoded")
  PASS_EQUAL([c string], @"example:/dir/c%20d.txt?x=1#top",
    "a path set: the string still has no //")
  PASS_EQUAL([[c URL] absoluteString], @"example:/dir/c%20d.txt?x=1#top",
    "a path set: so has the URL")
  PASS_EQUAL([[c URL] path], @"/dir/c d.txt", "a path set: the URL's path")

  c = AUTORELEASE([NSURLComponents new]);
  [c setScheme: @"example"];
  [c setPath: @"/a/b"];
  PASS_EQUAL([c string], @"example:/a/b", "made from parts: no //")
  PASS_EQUAL([[c URL] absoluteString], @"example:/a/b", "made from parts: its URL")
  PASS_EQUAL([[c URL] path], @"/a/b", "made from parts: its URL's path")

  c = AUTORELEASE([NSURLComponents new]);
  [c setScheme: @"example"];
  [c setPath: @"a/b"];
  PASS_EQUAL([c string], @"example:a/b", "a relative path: the string")
  PASS([[c URL] path] == nil, "a relative path: its URL is opaque, with no path")

  c = [NSURLComponents componentsWithString: @"example:/"];
  PASS_EQUAL([c path], @"/", "the root: its path is /")
  PASS_EQUAL([[c URL] absoluteString], @"example:/", "the root: its URL")

  c = [NSURLComponents componentsWithString: @"example:///a/b"];
  PASS_EQUAL([c path], @"/a/b", "an empty authority: the path")
  PASS_EQUAL([c string], @"example:///a/b", "an empty authority: kept in the string")
  PASS_EQUAL([[c URL] absoluteString], @"example:///a/b",
    "an empty authority: kept in the URL")

  c = [NSURLComponents componentsWithURL:
    [NSURL URLWithString: @"c/d?q" relativeToURL:
      [NSURL URLWithString: @"example:/a/b"]] resolvingAgainstBaseURL: YES];
  PASS_EQUAL([c path], @"/a/c/d", "resolved against one: the path")
  PASS_EQUAL([c string], @"example:///a/c/d?q",
    "resolved against one: the string, with an empty authority")

  c = AUTORELEASE([NSURLComponents new]);
  [c setScheme: @"file"];
  [c setPath: @"/tmp/x"];
  PASS_EQUAL([c string], @"file:/tmp/x", "a file: URL from parts: the string")
  PASS_EQUAL([[c URL] path], @"/tmp/x", "a file: URL from parts: its URL's path")
  PASS([[c URL] isFileURL], "a file: URL from parts: its URL is a file URL")

  END_SET("NSURLComponents <scheme>:/<path>, a path with no authority")
  return 0;
}
