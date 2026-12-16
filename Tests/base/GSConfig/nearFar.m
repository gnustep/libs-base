/* near and far are names a program may use: on Windows <windows.h>, which
   GSConfig.h includes, kept them as macros for the 16-bit pointer
   qualifiers, expanding to nothing, and a variable or a selector's part
   named either did not compile. */
#import "Testing.h"
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>

@interface Pair : NSObject
- (NSString *) from: (NSString *)near to: (NSString *)far;
@end

@implementation Pair
- (NSString *) from: (NSString *)near to: (NSString *)far
{
  return [NSString stringWithFormat: @"%@-%@", near, far];
}
@end

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSString		*near = @"here";
  NSString		*far = @"there";
  Pair			*p = [Pair new];

  PASS_EQUAL([p from: near to: far], @"here-there",
    "near and far can be a program's own names")
  [p release];
  [arp release]; arp = nil;
  return 0;
}
