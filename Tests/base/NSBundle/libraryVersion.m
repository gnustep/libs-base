#import "Testing.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSFileManager.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSString.h>

/* gnustep-make installs a library's resources under its interface
 * version, by default the major version alone, while the version taken
 * from the library's file name (libFoo.so.3.1.0) is major.minor.
 */
int main()
{
  START_SET("bundle for library")
  NSFileManager		*fm = [NSFileManager defaultManager];
  NSString		*libraries;
  NSString		*top;
  NSString		*resources;
  NSBundle		*bundle;

  libraries = [[NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
    NSUserDomainMask, YES) firstObject]
    stringByAppendingPathComponent: @"Libraries"];
  top = [libraries stringByAppendingPathComponent: @"GSTestLibraryVersion"];
  resources = [top stringByAppendingPathComponent: @"Versions/3/Resources"];
  resources = [resources stringByResolvingSymlinksInPath];
  [fm removeItemAtPath: top error: NULL];
  PASS([fm createDirectoryAtPath: resources
     withIntermediateDirectories: YES
		      attributes: nil
			   error: NULL],
    "a library's resources made under its major version");

  bundle = [NSBundle bundleForLibrary: @"GSTestLibraryVersion"
			      version: @"3"];
  PASS_EQUAL([bundle bundlePath], resources,
    "+bundleForLibrary:version: finds them by the major version");
  bundle = [NSBundle bundleForLibrary: @"GSTestLibraryVersion"
			      version: @"3.1"];
  PASS_EQUAL([bundle bundlePath], resources,
    "+bundleForLibrary:version: finds them by major.minor too");
  bundle = [NSBundle bundleForLibrary: @"GSTestLibraryVersion"
			      version: @"4.0"];
  PASS(bundle == nil,
    "+bundleForLibrary:version: finds none for another major version");

  [fm removeItemAtPath: top error: NULL];
  END_SET("bundle for library")

  return 0;
}
