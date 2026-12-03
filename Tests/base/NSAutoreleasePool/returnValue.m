#import "ObjectTesting.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSString.h>
#import <Foundation/NSThread.h>
#import <Foundation/NSValue.h>

static int	freed = 0;

@interface RVObject : NSObject
@end
@implementation RVObject
- (void) dealloc
{
  freed++;
  [super dealloc];
}
@end

@interface RVCounted : NSObject
{
@public
  int	retains;
  int	releases;
  int	autoreleases;
}
@end
@implementation RVCounted
- (id) retain
{
  retains++;
  return self;
}
- (oneway void) release
{
  releases++;
}
- (id) autorelease
{
  autoreleases++;
  return self;
}
@end

@interface RVSource : NSObject
@end
@implementation RVSource
- (id) fresh
{
  RETURN_AUTORELEASE([RVObject new]);
}
- (id) again: (id)o
{
  RETURN_AUTORELEASE(RETAIN(o));
}
- (id) plain: (id)o
{
  return AUTORELEASE(RETAIN(o));
}
- (id) unretained: (id)o
{
  return o;
}
- (id) pooled
{
  id	o = [RVObject new];

  ENTER_POOL
  AUTORELEASE([RVObject new]);
  LEAVE_POOL
  RETURN_AUTORELEASE(o);
}
- (id) none
{
  RETURN_AUTORELEASE(nil);
}
@end

#if defined(OBJC_CAP_ARC)

#define	TAKE(x)	objc_retainAutoreleasedReturnValue(x)
#define	IN_POOL(o)	[NSAutoreleasePool autoreleaseCountForObject: o]

static volatile BOOL	threadDone = NO;
static BOOL		threadTaken = NO;
static BOOL		threadFreed = NO;

@interface RVThread : NSObject
@end
@implementation RVThread
+ (void) run: (id)source
{
  NSAutoreleasePool	*p = [NSAutoreleasePool new];
  int			before = freed;
  id			r = TAKE([source fresh]);

  threadTaken = (IN_POOL(r) == 0);
  [r release];
  threadFreed = (freed == before + 1);
  [p release];
  threadDone = YES;
}
@end

#endif

int main()
{
  START_SET("NSAutoreleasePool return values")
#if defined(OBJC_CAP_ARC)
  RVSource		*s = [RVSource new];
  NSAutoreleasePool	*p;
  RVCounted		*c;
  id			o, r, r2, a;
  unsigned		n;

  p = [NSAutoreleasePool new];
  freed = 0;
  r = TAKE([s fresh]);
  PASS(IN_POOL(r) == 0, "a new object is taken back")
  [r release];
  PASS(freed == 1, "and goes when the caller lets it go")
  [p release];

  p = [NSAutoreleasePool new];
  freed = 0;
  o = AUTORELEASE([RVObject new]);
  r = TAKE([s again: o]);
  PASS(IN_POOL(o) == 1, "an object already in the pool stays there once")
  [r release];
  PASS(freed == 0, "and lives until the pool goes")
  [p release];
  PASS(freed == 1, "and then goes")

  p = [NSAutoreleasePool new];
  freed = 0;
  o = [RVObject new];
  r = TAKE([s again: o]);
  r2 = TAKE([s again: o]);
  PASS(IN_POOL(o) == 0 && [o retainCount] == 3,
    "the same object returned twice is taken back twice")
  [r release]; [r2 release]; [o release];
  PASS(freed == 1, "and goes when the caller lets it go")
  [p release];

  p = [NSAutoreleasePool new];
  freed = 0;
  r = [s fresh];
  PASS(IN_POOL(r) == 1, "a result nobody takes stays in the pool")
  [p release];
  PASS(freed == 1, "and goes with it")

  p = [NSAutoreleasePool new];
  freed = 0;
  a = [s fresh];
  o = [RVObject new];
  r = TAKE([s plain: o]);
  [o release];
  PASS(freed == 0 && IN_POOL(a) == 1, "a result nobody took is left alone")
  [r release];
  [p release];
  PASS(freed == 2, "and both go with the pool")

  p = [NSAutoreleasePool new];
  freed = 0;
  ENTER_POOL
  [s fresh];
  LEAVE_POOL
  o = [RVObject new];
  AUTORELEASE(o);
  r = TAKE([s unretained: o]);
  [r release];
  testHopeful = YES;
  PASS(freed == 1, "a value the pool holds for someone else is left there")
  testHopeful = NO;
  [p release];

  p = [NSAutoreleasePool new];
  n = [p autoreleaseCount];
  freed = 0;
  r = TAKE([s pooled]);
  PASS(IN_POOL(r) == 0 && [p autoreleaseCount] == n && freed == 1,
    "a result returned after an inner pool is taken back")
  [r release];
  n = [p autoreleaseCount];
  r = TAKE([s none]);
  PASS(r == nil && [p autoreleaseCount] == n, "nil is returned")
  [p release];

  p = [NSAutoreleasePool new];
  c = [RVCounted new];
  r = TAKE([s again: c]);
  [r release];
  PASS(c->retains == c->releases + c->autoreleases,
    "an object with its own retain and release stays balanced")
  [p release];
  [c dealloc];

  p = [NSAutoreleasePool new];
  o = @"a constant string, not a tagged one";
  n = [p autoreleaseCount];
  r = TAKE([s again: o]);
  PASS(r == o && [p autoreleaseCount] == n, "a constant string is returned")
  [r release];
  o = [NSNumber numberWithInt: 7];
  n = [p autoreleaseCount];
  r = TAKE([s again: o]);
  PASS(r == o && [p autoreleaseCount] == n, "a small number is returned")
  [r release];
  [p release];

  p = [NSAutoreleasePool new];
  a = [s fresh];
  [NSThread detachNewThreadSelector: @selector(run:)
			   toTarget: [RVThread class]
			 withObject: s];
  while (threadDone == NO)
    {
      [NSThread sleepForTimeInterval: 0.01];
    }
  PASS(threadTaken && threadFreed, "another thread takes its own result back")
  PASS(IN_POOL(a) == 1, "and leaves this thread's result alone")
  [p release];

  [s release];
#else
  SKIP("the runtime has no ARC support")
#endif
  END_SET("NSAutoreleasePool return values")
  return 0;
}
