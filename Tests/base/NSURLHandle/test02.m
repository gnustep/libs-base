#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ObjectTesting.h"
#import "../NSURL/Helpers/Launch.h"

int main(int argc, char **argv)
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSString		*helpers;
  NSData		*resp;
  NSData		*rxd;
  NSTask		*t;

  START_SET("Cached handles and different URLs")

#if defined(_WIN64) && defined(_MSC_VER)
  SKIP("Known to crash on 64-bit Windows with Clang/MSVC.")
#elif defined(_WIN32)
  testHopeful = YES;
#endif

  resp = [NSData dataWithBytes: "Hello\r\n" length: 7];
  helpers = [[NSFileManager defaultManager] currentDirectoryPath];
  helpers = [helpers stringByAppendingPathComponent: @"Helpers"];
  helpers = [helpers stringByAppendingPathComponent: @"obj"];
  t = [NSTask launchedHelperWithLaunchPath:
    [helpers stringByAppendingPathComponent: @"StatusServer"]
				 arguments: nil
				   timeout: 10.0];

  if (t != nil)
    {
      rxd = [NSData dataWithContentsOfURL:
	[NSURL URLWithString: @"http://localhost:1234/200"]];
      PASS_EQUAL(rxd, resp, "the first URL on a host gets its data")

      rxd = [NSData dataWithContentsOfURL:
	[NSURL URLWithString: @"http://localhost:1234/404"]];
      PASS(NO == [rxd isEqual: resp],
	"a second URL on the same host is loaded, not given the first one's data")

      rxd = [NSData dataWithContentsOfURL:
	[NSURL URLWithString: @"http://localhost:1234/200"]];
      PASS_EQUAL(rxd, resp, "the first URL again gets its data")

      [t terminate];
      [t waitUntilExit];
    }

  END_SET("Cached handles and different URLs")

  [arp release];
  return 0;
}
