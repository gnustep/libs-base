/* On Windows an application's executable is <name>.exe: -executablePath
   finds it, as it finds a library bundle's <name>.dll. */
#import "Testing.h"
#import "ObjectTesting.h"
#import <Foundation/NSBundle.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSFileManager.h>
#import <Foundation/NSProcessInfo.h>

int main()
{
  START_SET("NSBundle executablePath of an application on Windows")
#if defined(_WIN32)
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSFileManager		*mgr = [NSFileManager defaultManager];
  NSString		*dir = [NSTemporaryDirectory()
    stringByAppendingPathComponent: [[NSProcessInfo processInfo]
      globallyUniqueString]];
  NSString		*app = [dir stringByAppendingPathComponent: @"Foo.app"];
  NSString		*res = [app stringByAppendingPathComponent: @"Resources"];
  NSString		*exe = [app stringByAppendingPathComponent: @"Foo.exe"];
  NSDictionary		*info = [NSDictionary dictionaryWithObject: @"Foo"
					      forKey: @"NSExecutable"];
  NSBundle		*bundle;

  [mgr createDirectoryAtPath: res withIntermediateDirectories: YES
    attributes: nil error: NULL];
  [info writeToFile: [res stringByAppendingPathComponent: @"Info-gnustep.plist"]
	 atomically: NO];
  [mgr createFileAtPath: exe contents: [NSData data] attributes: nil];

  bundle = [NSBundle bundleWithPath: app];
  PASS(bundle != nil, "the application is a bundle");
  PASS_EQUAL([[bundle executablePath] lastPathComponent], @"Foo.exe",
    "its executable path is its .exe");

  [mgr removeItemAtPath: dir error: NULL];
  [arp release];
#else
  SKIP("an application's executable has no .exe here")
#endif
  END_SET("NSBundle executablePath of an application on Windows")
  return 0;
}
