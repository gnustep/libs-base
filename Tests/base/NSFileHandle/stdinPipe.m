/* A program whose standard input is a pipe (a server a parent talks to over
 * one) reads it in the background as any other, and what it writes to a
 * standard output that is a pipe is what it wrote.  On Windows the standard
 * input was taken to be a console's whatever it was, and a pipe's could not
 * be read: peeking at it as a console failed, again and again.  And the
 * standard streams were in text mode, each \n written becoming \r\n.
 */
#import <Foundation/NSTask.h>
#import <Foundation/NSFileHandle.h>
#import <Foundation/NSFileManager.h>
#import <Foundation/NSData.h>
#import <Foundation/NSString.h>
#import <Foundation/NSAutoreleasePool.h>
#import "ObjectTesting.h"

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSString		*path;
  NSTask		*task;
  NSPipe		*input;
  NSPipe		*output;
  NSData		*data;
  NSString		*read;
  int			status;

  START_SET("NSFileHandle standard input from a pipe")

  path = [[[[NSFileManager defaultManager] currentDirectoryPath]
    stringByAppendingPathComponent: @"Helpers"]
    stringByAppendingPathComponent: @"obj"];
  path = [path stringByAppendingPathComponent: @"stdinread"];
#if defined(_WIN32)
  path = [path stringByAppendingPathExtension: @"exe"];
#endif
  task = AUTORELEASE([[NSTask alloc] init]);
  input = [NSPipe pipe];
  output = [NSPipe pipe];
  [task setLaunchPath: path];
  [task setStandardInput: input];
  [task setStandardOutput: output];
  [task launch];
  [[input fileHandleForWriting] writeData:
    [@"hello\r\n\r\nworld\n" dataUsingEncoding: NSASCIIStringEncoding]];
  [[input fileHandleForWriting] closeFile];
  data = [[output fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  read = AUTORELEASE([[NSString alloc] initWithData: data
    encoding: NSASCIIStringEncoding]);

  PASS_EQUAL(read, @"hello\r\n\r\nworld\n",
    "what was written to its pipe is read, and written back, byte for byte")
  status = [task terminationStatus];
  NSLog(@"Termination status %d", status);
  PASS(0 == status, "and it ends as having read it")

  END_SET("NSFileHandle standard input from a pipe")
  [arp release];
  return 0;
}
