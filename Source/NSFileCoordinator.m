/** Definition of class NSFileCoordinator
   Copyright (C) 2019 Free Software Foundation, Inc.
   
   Implemented by: 	Gregory Casamento <greg.casamento@gmail.com>
   Date: 	Sep 2019
   Original File by: Daniel Ferreira

   This file is part of the GNUstep Library.
   
   This library is free software; you can redistribute it and/or
   modify it under the terms of the GNU Lesser General Public
   License as published by the Free Software Foundation; either
   version 2 of the License, or (at your option) any later version.
   
   This library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
   Lesser General Public License for more details.
   
   You should have received a copy of the GNU Lesser General Public
   License along with this library; if not, write to the Free
   Software Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
*/

#import "common.h"
#import "GSPThread.h"
#import <Foundation/NSFileCoordinator.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSFilePresenter.h>
#import <Foundation/NSOperation.h>
#import <Foundation/NSString.h>

static NSMutableArray *__presenters = nil;
static gs_mutex_t __presentersLock = GS_MUTEX_INIT_STATIC;
static unsigned int __pid = 0;

static NSString *
presentedPathForURL(NSURL *url)
{
  if ([url isFileURL])
    {
      return [[url path] stringByStandardizingPath];
    }
  return [url absoluteString];
}

/* Presenters are messaged outside the lock, as they may add or remove
 * presenters themselves.
 */
static NSArray *
presentersForURL(NSURL *url)
{
  NSMutableArray	*result = [NSMutableArray array];
  NSArray		*presenters;
  NSString		*path;
  NSEnumerator		*en;
  id<NSFilePresenter>	p;

  if (url == nil)
    {
      return result;
    }
  path = presentedPathForURL(url);

  GS_MUTEX_LOCK(__presentersLock);
  presenters = AUTORELEASE([__presenters copy]);
  GS_MUTEX_UNLOCK(__presentersLock);

  en = [presenters objectEnumerator];
  while ((p = [en nextObject]) != nil)
    {
      NSURL	*presentedURL = [p presentedItemURL];

      if (presentedURL != nil
	&& [presentedPathForURL(presentedURL) isEqualToString: path])
	{
	  [result addObject: p];
	}
    }
  return result;
}

static void
savePresentedItemChangesForURL(NSURL *url)
{
  NSEnumerator		*en = [presentersForURL(url) objectEnumerator];
  id<NSFilePresenter>	p;

  while ((p = [en nextObject]) != nil)
    {
      if ([p respondsToSelector:
	@selector(savePresentedItemChangesWithCompletionHandler:)])
	{
#if __has_feature(blocks)
	  [p savePresentedItemChangesWithCompletionHandler:
	    ^(NSError *error) {}];
#else
	  [p savePresentedItemChangesWithCompletionHandler: NULL];
#endif
	}
    }
}

@implementation NSFileAccessIntent
- (instancetype) init
{
  self = [super init];
  if (self != nil)
    {
      _url = nil;
      _isRead = NO;
      _options = 0L;
    }
  return self;
}

+ (instancetype) readingIntentWithURL: (NSURL *)url
                              options: (NSFileCoordinatorReadingOptions)options
{
  NSFileAccessIntent *result = [[self alloc] init];

  ASSIGNCOPY(result->_url, url);
  result->_options = options;
  result->_isRead = YES;
  return AUTORELEASE(result);
}

+ (instancetype) writingIntentWithURL: (NSURL *)url
                              options: (NSFileCoordinatorWritingOptions)options
{
  NSFileAccessIntent *result = [[self alloc] init];

  ASSIGNCOPY(result->_url, url);
  result->_options = options;
  result->_isRead = NO;
  return AUTORELEASE(result);
}

- (NSURL *) URL
{
  return _url;
}
@end

@implementation NSFileCoordinator

+ (void) initialize
{
  if (self == [NSFileCoordinator class])
    {
      __presenters = [[NSMutableArray alloc] init];
    }
}

+ (NSArray *) filePresenters
{
  NSArray	*presenters;

  GS_MUTEX_LOCK(__presentersLock);
  presenters = AUTORELEASE([__presenters copy]);
  GS_MUTEX_UNLOCK(__presentersLock);
  return presenters;
}

+ (void) addFilePresenter: (id<NSFilePresenter>)presenter
{
  if (presenter == nil)
    {
      return;
    }
  GS_MUTEX_LOCK(__presentersLock);
  if ([__presenters indexOfObjectIdenticalTo: presenter] == NSNotFound)
    {
      [__presenters addObject: presenter];
    }
  GS_MUTEX_UNLOCK(__presentersLock);
}

+ (void) removeFilePresenter: (id<NSFilePresenter>)presenter
{
  id		removed = nil;
  NSUInteger	index;

  if (presenter == nil)
    {
      return;
    }
  GS_MUTEX_LOCK(__presentersLock);
  index = [__presenters indexOfObjectIdenticalTo: presenter];
  if (index != NSNotFound)
    {
      /* Released outside the lock, so that the presenter's -dealloc can
       * call back into NSFileCoordinator.
       */
      removed = RETAIN([__presenters objectAtIndex: index]);
      [__presenters removeObjectAtIndex: index];
    }
  GS_MUTEX_UNLOCK(__presentersLock);
  RELEASE(removed);
}

- (instancetype) init
{
  self = [super init];
  if (self != nil)
    {
      NSString *p = nil;

      __pid++;
      p = [NSString stringWithFormat: @"%d",__pid];
      _purposeIdentifier = RETAIN(p);
      _isCancelled = NO;
    }
  return self;
}

- (NSString *) purposeIdentifier
{
  return _purposeIdentifier;
}

- (void) setPurposeIdentifier: (NSString *)ident  // copy
{
  ASSIGNCOPY(_purposeIdentifier, ident);
}

- (void)cancel
{
  _isCancelled = YES;
}

- (void)coordinateAccessWithIntents: (NSArray *)intents
                              queue: (NSOperationQueue *)queue
                         byAccessor: (GSAccessorCallbackHandler)accessor
{
  NSEnumerator *en = [intents objectEnumerator];
  
  while ([en nextObject] != nil)
    {
      NSBlockOperation *op;

#pragma GCC diagnostic push 
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
      op = [NSBlockOperation
	blockOperationWithBlock: (GSBlockOperationBlock)accessor];
      [queue addOperation: op];
#pragma GCC diagnostic pop 
    }
}

- (void) coordinateReadingItemAtURL: (NSURL *)readingURL
  options: (NSFileCoordinatorReadingOptions)readingOptions
  writingItemAtURL: (NSURL *)writingURL
  options: (NSFileCoordinatorWritingOptions)writingOptions
  error: (NSError **)outError
  byAccessor: (GSNoEscapeReadWriteHandler)readerWriter
{
  if ((readingOptions & NSFileCoordinatorReadingWithoutChanges) == 0)
    {
      savePresentedItemChangesForURL(readingURL);
    }
  
  if ((writingOptions & NSFileCoordinatorWritingForMerging) != 0)
    {
      savePresentedItemChangesForURL(writingURL);
    }
  CALL_BLOCK(readerWriter, readingURL, writingURL);
}
                 
- (void) coordinateReadingItemAtURL: (NSURL *)url
                            options: (NSFileCoordinatorReadingOptions)options
                              error: (NSError **)outError
                         byAccessor: (GSNoEscapeNewURLHandler)reader
{
  if ((options & NSFileCoordinatorReadingWithoutChanges) == 0)
    {
      savePresentedItemChangesForURL(url);
    }
  CALL_BLOCK(reader, url);
}
                 
- (void) coordinateWritingItemAtURL: (NSURL *)url
                            options: (NSFileCoordinatorWritingOptions)options
                              error: (NSError **)outError
                         byAccessor: (GSNoEscapeNewURLHandler)writer
{
  if ((options & NSFileCoordinatorWritingForMerging) != 0)
    {
      savePresentedItemChangesForURL(url);
    }
  CALL_BLOCK(writer, url);
}

- (void) coordinateWritingItemAtURL: (NSURL *)url1
                            options: (NSFileCoordinatorWritingOptions)options1
                   writingItemAtURL: (NSURL *)url2
                            options: (NSFileCoordinatorWritingOptions)options2
                              error: (NSError **)outError
                         byAccessor: (GSDualWriteURLCallbackHandler)writer
{
  if ((options1 & NSFileCoordinatorWritingForMerging) != 0)
    {
      savePresentedItemChangesForURL(url1);
    }

  if ((options2 & NSFileCoordinatorWritingForMerging) != 0)
    {
      savePresentedItemChangesForURL(url2);
    }
  CALL_BLOCK(writer, url1, url2);  
}

- (void) itemAtURL: (NSURL *)oldURL didMoveToURL: (NSURL *)newURL
{
  NSEnumerator		*en = [presentersForURL(oldURL) objectEnumerator];
  id<NSFilePresenter>	p;

  while ((p = [en nextObject]) != nil)
    {
      if ([p respondsToSelector: @selector(presentedItemDidMoveToURL:)])
	{
	  [p presentedItemDidMoveToURL: newURL];
	}
    }
}

- (void) itemAtURL: (NSURL *)oldURL willMoveToURL: (NSURL *)newURL 
{
  NSEnumerator		*en = [presentersForURL(oldURL) objectEnumerator];
  id<NSFilePresenter>	p;

  while ((p = [en nextObject]) != nil)
    {
      if ([p respondsToSelector: @selector(presentedItemDidChange)])
	{
	  [p presentedItemDidChange]; // there is no "Will" method for this, so I am a bit perplexed.
	}
    }
}

- (void) itemAtURL: (NSURL *)url
  didChangeUbiquityAttributes: (NSSet *)attributes
{
  NSEnumerator		*en = [presentersForURL(url) objectEnumerator];
  id<NSFilePresenter>	p;

  while ((p = [en nextObject]) != nil)
    {
      if ([p respondsToSelector:
	@selector(presentedItemDidChangeUbiquityAttributes:)])
	{
	  [p presentedItemDidChangeUbiquityAttributes: attributes];
	}
    }
}

- (void) prepareForReadingItemsAtURLs: (NSArray *)readingURLs
  options: (NSFileCoordinatorReadingOptions)readingOptions
  writingItemsAtURLs: (NSArray *)writingURLs
  options: (NSFileCoordinatorWritingOptions)writingOptions
  error: (NSError **)outError
  byAccessor: (GSBatchAccessorCompositeBlock)batchAccessor
{
  if ((readingOptions & NSFileCoordinatorReadingWithoutChanges) == 0)
    {
      NSEnumerator      *en = [readingURLs objectEnumerator];
      NSURL             *aurl = nil;

      while ((aurl = [en nextObject]) != nil)
        {
          savePresentedItemChangesForURL(aurl);
        }
    }
  if ((writingOptions & NSFileCoordinatorWritingForMerging) != 0)
    {
      NSEnumerator      *en = [writingURLs objectEnumerator];
      NSURL             *aurl = nil;

      while ((aurl = [en nextObject]) != nil)
        {
          savePresentedItemChangesForURL(aurl);
        }
    }
   // CALL_BLOCK(batchAccessor, batchAccessor.argTys[0]); // NOT SURE HOW TO CALL COMPOSITE BLOCK
}

@end
