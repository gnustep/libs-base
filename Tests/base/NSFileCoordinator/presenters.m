#import "Testing.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSFileCoordinator.h>
#import <Foundation/NSFilePresenter.h>
#import <Foundation/NSOperation.h>
#import <Foundation/NSURL.h>

/* Implements only the required NSFilePresenter methods.
 */
@interface MinimalPresenter : NSObject <NSFilePresenter>
{
  NSURL			*_url;
  NSOperationQueue	*_queue;
}
- (instancetype) initWithURL: (NSURL *)url;
@end

@implementation MinimalPresenter
- (instancetype) initWithURL: (NSURL *)url
{
  if ((self = [super init]) != nil)
    {
      ASSIGN(_url, url);
      _queue = [NSOperationQueue new];
      [_queue setMaxConcurrentOperationCount: 1];
    }
  return self;
}
- (void) dealloc
{
  RELEASE(_url);
  RELEASE(_queue);
  [super dealloc];
}
- (NSURL *) presentedItemURL
{
  return _url;
}
/* Not the main queue: Apple messages presenters on their queue and waits,
 * so coordinating on the main thread would deadlock.
 */
- (NSOperationQueue *) presentedItemOperationQueue
{
  return _queue;
}
@end

@interface SavingPresenter : MinimalPresenter
{
@public
  unsigned	saveCount;
}
@end

@implementation SavingPresenter
- (void) savePresentedItemChangesWithCompletionHandler:
  (GSFilePresentedItemChangesWithCompletionHandler)completionHandler
{
  saveCount++;
  if (completionHandler != NULL)
    {
      CALL_BLOCK(completionHandler, nil);
    }
}
@end

static NSUInteger	presentersAfterDealloc = NSNotFound;

/* Unregisters itself when deallocated, as many presenters do.
 */
@interface UnregisteringPresenter : MinimalPresenter
@end

@implementation UnregisteringPresenter
- (void) dealloc
{
  [NSFileCoordinator removeFilePresenter: self];
  presentersAfterDealloc = [[NSFileCoordinator filePresenters] count];
  [super dealloc];
}
@end

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  NSURL			*url = [NSURL fileURLWithPath: @"/tmp/coordinated"];
  NSURL			*slashURL = [NSURL fileURLWithPath: @"/tmp/coordinated/"];
  MinimalPresenter	*minimal;
  MinimalPresenter	*unregistering;
  SavingPresenter	*first;
  SavingPresenter	*second;

  START_SET("NSFileCoordinator presenters")

  minimal = AUTORELEASE([[MinimalPresenter alloc] initWithURL: url]);
  PASS_RUNS([NSFileCoordinator addFilePresenter: minimal],
    "a presenter with only the required methods can be added")
  PASS([[NSFileCoordinator filePresenters] containsObject: minimal],
    "an added presenter is listed")
  PASS_RUNS([NSFileCoordinator removeFilePresenter: minimal],
    "a presenter with only the required methods can be removed")
  PASS(![[NSFileCoordinator filePresenters] containsObject: minimal],
    "a removed presenter is no longer listed")

  unregistering = [[UnregisteringPresenter alloc] initWithURL: url];
  [NSFileCoordinator addFilePresenter: unregistering];
  RELEASE(unregistering);
  [NSFileCoordinator removeFilePresenter: unregistering];
  PASS(presentersAfterDealloc == 0,
    "a presenter released on removal can use NSFileCoordinator in -dealloc")

  first = AUTORELEASE([[SavingPresenter alloc] initWithURL: url]);
  second = AUTORELEASE([[SavingPresenter alloc] initWithURL: slashURL]);
  [NSFileCoordinator addFilePresenter: first];
  [NSFileCoordinator addFilePresenter: second];
  [NSFileCoordinator addFilePresenter: first];
  PASS([[NSFileCoordinator filePresenters] count] == 2,
    "adding a presenter twice lists it once")

# if __has_feature(blocks)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
  {
    NSFileCoordinator	*coordinator;

    coordinator = AUTORELEASE([[NSFileCoordinator alloc] init]);
    [coordinator coordinateWritingItemAtURL: url
				    options: 0
				      error: NULL
				 byAccessor: ^(NSURL *newURL) {}];
    PASS(first->saveCount == 0 && second->saveCount == 0,
      "a plain coordinated write doesn't ask presenters to save")

    [coordinator coordinateWritingItemAtURL: url
				    options: NSFileCoordinatorWritingForMerging
				      error: NULL
				 byAccessor: ^(NSURL *newURL) {}];
    PASS(first->saveCount == 1 && second->saveCount == 1,
      "a coordinated merging write asks every presenter of the item to save")

    [coordinator coordinateReadingItemAtURL: url
				    options: 0
				      error: NULL
				 byAccessor: ^(NSURL *newURL) {}];
    PASS(first->saveCount == 2 && second->saveCount == 2,
      "a coordinated read asks every presenter of the item to save")

    [NSFileCoordinator removeFilePresenter: first];
    [coordinator coordinateWritingItemAtURL: url
				    options: NSFileCoordinatorWritingForMerging
				      error: NULL
				 byAccessor: ^(NSURL *newURL) {}];
    PASS(first->saveCount == 2 && second->saveCount == 3,
      "removing one presenter of an item keeps the others")
  }
#pragma GCC diagnostic pop
# else
  SKIP("blocks support unavailable")
# endif

  [NSFileCoordinator removeFilePresenter: first];
  [NSFileCoordinator removeFilePresenter: second];

  END_SET("NSFileCoordinator presenters")

  [arp release];
  return 0;
}
