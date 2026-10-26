/* On Windows a task is started with its window hidden (SW_HIDE), so that a
   console program shows no console; but a GUI program's first window would
   take that show state too.  A GUI program is started without one. */
#import <Foundation/NSTask.h>
#import <Foundation/NSFileHandle.h>
#import <Foundation/NSFileManager.h>
#import <Foundation/NSData.h>
#import <Foundation/NSString.h>
#import <Foundation/NSCharacterSet.h>
#import <Foundation/NSAutoreleasePool.h>
#import "ObjectTesting.h"

#if defined(_WIN32)
static NSString *
startedAs(NSString *helper)
{
  NSString	*path = [[[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"Helpers"]
    stringByAppendingPathComponent: @"obj"]
    stringByAppendingPathComponent: helper];
  NSTask	*task = AUTORELEASE([[NSTask alloc] init]);
  NSPipe	*pipe = [NSPipe pipe];
  NSData	*data;

  [task setLaunchPath: path];
  [task setStandardOutput: pipe];
  [task launch];
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  /* Its first line, without the \r a console's text mode adds. */
  return [[[AUTORELEASE([[NSString alloc] initWithData: data
    encoding: NSASCIIStringEncoding]) componentsSeparatedByString: @"\n"]
    objectAtIndex: 0] stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}
#endif

int main()
{
  START_SET("NSTask show state on Windows")
#if defined(_WIN32)
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSString		*console = startedAs(@"startupinfo.exe");
  NSString		*gui = startedAs(@"startupinfogui.exe");

  /* SW_HIDE is 0 */
  PASS_EQUAL(console, @"1 0", "a console program is started hidden");
  PASS([gui hasPrefix: @"0 "], "a GUI program is started with no show state");
  [arp release];
#else
  SKIP("STARTUPINFO is Windows'")
#endif
  END_SET("NSTask show state on Windows")
  return 0;
}
