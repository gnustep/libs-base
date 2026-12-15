#import "Testing.h"
#import <Foundation/Foundation.h>

@interface PipeWriter : NSObject
+ (void) write: (NSFileHandle*)handle;
@end

@implementation PipeWriter
+ (void) write: (NSFileHandle*)handle
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  [NSThread sleepForTimeInterval: 0.5];
  [handle writeData: [@"hello" dataUsingEncoding: NSUTF8StringEncoding]];
  [NSThread sleepForTimeInterval: 0.5];
  [handle closeFile];
  [arp release];
}
@end

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSPipe        *pipe = [NSPipe pipe];
  NSFileHandle  *reading = [pipe fileHandleForReading];
  NSData        *data = nil;
  NSString      *raised = nil;

  [NSThread detachNewThreadSelector: @selector(write:)
                           toTarget: [PipeWriter class]
                         withObject: [pipe fileHandleForWriting]];

  NS_DURING
    data = [reading availableData];
  NS_HANDLER
    raised = [localException reason];
  NS_ENDHANDLER
  PASS(raised == nil, "-availableData on an empty pipe waits rather than raising");
  PASS_EQUAL(data, [@"hello" dataUsingEncoding: NSUTF8StringEncoding],
    "-availableData returns what is written to the pipe");

  raised = nil;
  data = nil;
  NS_DURING
    data = [reading availableData];
  NS_HANDLER
    raised = [localException reason];
  NS_ENDHANDLER
  PASS(raised == nil && data != nil && [data length] == 0,
    "-availableData returns empty data once the pipe is closed");

  [arp release];
  return 0;
}
