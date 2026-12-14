#import "Testing.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSConnection.h>
#import <Foundation/NSPort.h>
#import <Foundation/NSPortNameServer.h>
#import <Foundation/NSString.h>

@interface NoReceivePort : NSPort
@end

@implementation NoReceivePort
+ (id) port
{
  return nil;
}
@end

@interface FixedNameServer : NSPortNameServer
@end

@implementation FixedNameServer
+ (id) allocWithZone: (NSZone*)z
{
  return NSAllocateObject(self, 0, z);
}

- (NSPort*) portForName: (NSString*)n onHost: (NSString*)h
{
  return AUTORELEASE([[NoReceivePort alloc] init]);
}
@end

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSPortNameServer	*server;
  NSConnection		*c;

  START_SET("NSConnection registered name without a usable port")

  server = [[FixedNameServer alloc] init];
  c = [NSConnection connectionWithRegisteredName: @"GSTestRegisteredService"
					    host: nil
				 usingNameServer: server];
  PASS(c == nil, "no connection when no receive port can be created")

  END_SET("NSConnection registered name without a usable port")

  [arp release];
  return 0;
}
