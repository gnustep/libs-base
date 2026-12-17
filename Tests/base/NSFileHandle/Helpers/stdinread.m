/* Reads its standard input in the background, as a program that serves
 * requests on it does, and writes what it read to its standard output,
 * both through NSFileHandle: 0 when something was read, 1 when nothing came
 * within five seconds.
 */
#import <Foundation/Foundation.h>

@interface	Reader : NSObject
{
@public
  NSData	*got;
  BOOL		done;
}
- (void) read: (NSNotification *)n;
@end

@implementation	Reader
- (void) dealloc
{
  DESTROY(got);
  DEALLOC
}
- (void) read: (NSNotification *)n
{
  got = RETAIN([[n userInfo] objectForKey: NSFileHandleNotificationDataItem]);
  done = YES;
}
@end

int
main(int argc, char **argv)
{
  int			status;
  ENTER_POOL
  NSFileHandle		*input = [NSFileHandle fileHandleWithStandardInput];
  Reader		*reader = AUTORELEASE([Reader new]);
  NSDate		*limit = [NSDate dateWithTimeIntervalSinceNow: 5.0];

  [[NSNotificationCenter defaultCenter] addObserver: reader
    selector: @selector(read:)
    name: NSFileHandleReadCompletionNotification
    object: input];
  [input readInBackgroundAndNotify];
  while (reader->done == NO && [limit timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
        beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }
  if ([reader->got length] > 0)
    {
      [[NSFileHandle fileHandleWithStandardOutput] writeData: reader->got];
    }
  status = [reader->got length] > 0 ? 0 : 1;
  LEAVE_POOL
  return status;
}
