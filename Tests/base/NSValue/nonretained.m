#import <Foundation/Foundation.h>
#import "Testing.h"

int main()
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *a = [NSMutableString stringWithString: @"x"];
  NSString *b = [NSMutableString stringWithString: @"x"];
  NSValue *va = [NSValue valueWithNonretainedObject: a];
  NSValue *vb = [NSValue valueWithNonretainedObject: b];

  PASS([va isEqual: [NSValue valueWithNonretainedObject: a]],
    "values of the same nonretained object are equal")
  PASS([va hash] == [[NSValue valueWithNonretainedObject: a] hash],
    "values of the same nonretained object have the same hash")
  PASS(![va isEqual: vb],
    "values of distinct but equal nonretained objects are not equal")
  PASS(([[NSSet setWithObjects: va, vb, nil] count]) == 2,
    "a set keeps values of distinct but equal nonretained objects apart")

  [arp release]; arp = nil;
  return 0;
}
