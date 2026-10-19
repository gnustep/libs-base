#import <Foundation/Foundation.h>
#import "Testing.h"

/* -[NSURLSessionTask state] returns a signed NSURLSessionTaskState, as in
 * Foundation, and so has the type of every other -state (NSCell's,
 * NSButton's, NSMenuItem's in the gui). */
int
main(void)
{
  START_SET("NSURLSessionTask state type")

#if GS_HAVE_NSURLSESSION
  NSMethodSignature *sig;

  sig = [NSURLSessionTask instanceMethodSignatureForSelector: @selector(state)];
  PASS(sig != nil, "NSURLSessionTask responds to -state");
  PASS(strcmp([sig methodReturnType], @encode(NSInteger)) == 0,
    "-[NSURLSessionTask state] returns NSInteger, as in Foundation (got %s)",
    [sig methodReturnType]);
  PASS(strcmp(@encode(NSURLSessionTaskState), @encode(NSInteger)) == 0,
    "NSURLSessionTaskState is NSInteger");
#else
  SKIP("NSURLSession not available")
#endif

  END_SET("NSURLSessionTask state type")
  return 0;
}
