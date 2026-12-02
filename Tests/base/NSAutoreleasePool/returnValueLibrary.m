#import "ObjectTesting.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSSortDescriptor.h>
#import <Foundation/NSString.h>

@interface RVItem : NSObject
{
  NSString	*name;
}
@end
@implementation RVItem
- (id) initWithName: (NSString*)aName
{
  if ((self = [super init]) != nil)
    {
      name = [aName copy];
    }
  return self;
}
- (void) dealloc
{
  [name release];
  [super dealloc];
}
- (NSString*) name
{
  return AUTORELEASE(RETAIN(name));
}
@end

#if defined(OBJC_CAP_ARC)
#define	LEFT(desc, ...) \
  do { \
    NSAutoreleasePool	*p = [NSAutoreleasePool new]; \
    unsigned		n = [p autoreleaseCount]; \
    id			r = objc_retainAutoreleasedReturnValue(__VA_ARGS__); \
    unsigned		left = [p autoreleaseCount] - n; \
    PASS(left == 0, "%s leaves nothing in the pool (%u)", desc, left) \
    [r release]; \
    [p release]; \
  } while (0)
#endif

int main()
{
  START_SET("NSAutoreleasePool library return values")
#if defined(OBJC_CAP_ARC)
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSMutableArray	*items = [NSMutableArray array];
  NSArray		*names;
  NSArray		*descriptors;
  int			i;

  for (i = 0; i < 20; i++)
    {
      NSString	*n = [NSString stringWithFormat: @"item %02d", 19 - i];

      [items addObject: AUTORELEASE([[RVItem alloc] initWithName: n])];
    }
  names = [items valueForKey: @"name"];
  descriptors = [NSArray arrayWithObject:
    [NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]];

  LEFT("+array", [NSMutableArray array]);
  LEFT("+dictionary", [NSMutableDictionary dictionary]);
  LEFT("+dictionaryWithObject:forKey:",
    [NSDictionary dictionaryWithObject: @"v" forKey: @"k"]);
  LEFT("+stringWithFormat:", [NSString stringWithFormat: @"%d", 42]);
  LEFT("+setWithArray:", [NSSet setWithArray: names]);
  LEFT("-stringByAppendingString:",
    [@"abc" stringByAppendingString: @"def"]);
  LEFT("-valueForKey:", [items valueForKey: @"name"]);
  LEFT("-componentsJoinedByString:", [names componentsJoinedByString: @","]);
  LEFT("-sortedArrayUsingDescriptors:",
    [items sortedArrayUsingDescriptors: descriptors]);

  [arp release];
#else
  SKIP("the runtime has no ARC support")
#endif
  END_SET("NSAutoreleasePool library return values")
  return 0;
}
