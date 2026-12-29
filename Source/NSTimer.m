/** Implementation of NSTimer for GNUstep
   Copyright (C) 1995, 1996, 1999 Free Software Foundation, Inc.

   Written by:  Andrew Kachites McCallum <mccallum@gnu.ai.mit.edu>
   Created: March 1996

   Rewrite by: Richard Frith-Macdonald <rfm@gnu.org>

   This file is part of the GNUstep Base Library.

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

   <title>NSTimer class reference</title>
   $Date$ $Revision$
   */

#import "common.h"
#define	EXPOSE_NSTimer_IVARS	1
#import "Foundation/NSTimer.h"
#import "Foundation/NSDate.h"
#import "Foundation/NSException.h"
#import "Foundation/NSRunLoop.h"
#import "Foundation/NSInvocation.h"

#import "GSPrivate.h"

/**
 * <p>An <code>NSTimer</code> provides a way to send a message at some time in
 * the future, possibly repeating every time a fixed interval has passed. To
 * use a timer, you can either create one that will automatically be added to
 * the run loop in the current thread (using the -addTimer:forMode: method),
 * or you can create it without adding it then add it to an [NSRunLoop]
 * explicitly later.
 * </p>
 * <p>NB. You may not use -init or +new to create a timer, as the timer must
 * be properly initialised to send an action after some interval.
 * </p>
 */
@implementation NSTimer

- (NSString*) description
{
  NSString      *s = [super description];

  if ([self isValid])
    {
      if (nil == _target)
	{
          s = [NSString stringWithFormat: @"%@ at %@ calls %@",
            s, [self fireDate], _block];
	}
      else if (_selector == 0)
        {
          s = [NSString stringWithFormat: @"%@ at %@ invokes %@",
            s, [self fireDate], _target];
        }
      else
        {
          s = [NSString stringWithFormat: @"%@ at %@ sends %@ to (%@)",
            s, [self fireDate], NSStringFromSelector(_selector), _target];
        }
      if (_modeMask)
	{
	  s = [s stringByAppendingFormat: @", scheduled in modes: 0x%0"PRIx64,
	    _modeMask];
	}
    }
  else
    {
      s = [NSString stringWithFormat: @"%@ (invalidated)", s];
    }
  return s;
}

/* For MacOS-X compatibility, this returns nil.
 */
- (id) init
{
  DESTROY(self);
  return nil;
}

/** <init />
 * Initialise the receive, a newly allocated NSTimer object.<br />
 * The ti argument specifies the time (in seconds) between the firing.
 * If it is less than or equal to 0.0 then a small interval is chosen
 * automatically.<br />
 * The fd argument specifies an initial fire date copied by the timer...
 * if it is not supplied (a nil object) then the ti argument is used to
 * create a start date relative to the current time.<br />
 * The f argument specifies whether the timer will fire repeatedly
 * or just once.<br />
 * If the selector argument is zero, then then object is an invocation
 * to be used when the timer fires.  otherwise, the object is sent the
 * message specified by the selector and with the timer as an argument.<br />
 * The object and info arguments will be retained until the timer is
 * invalidated.
 */
- (id) initWithFireDate: (NSDate*)fd
	       interval: (NSTimeInterval)ti
		 target: (id)object
	       selector: (SEL)selector
	       userInfo: (id)info
		repeats: (BOOL)f
{
  if (nil == (self = [super init]))
    {
      return nil;
    }
  if (ti <= 0.0)
    {
      ti = 0.0001;
    }
  if (fd == nil)
    {
      _date = [[NSDate allocWithZone: NSDefaultMallocZone()]
        initWithTimeIntervalSinceNow: ti];
    }
  else
    {
      _date = [fd copyWithZone: NSDefaultMallocZone()];
    }
  _target = RETAIN(object);
  _selector = selector;
  _info = RETAIN(info);
  if (f == YES)
    {
      _repeats = YES;
      _interval = ti;
    }
  else
    {
      _repeats = NO;
      _interval = 0.0;
    }
  return self;
}

- (instancetype) initWithFireDate: (NSDate *)date
                         interval: (NSTimeInterval)interval
                          repeats: (BOOL)repeats
                            block: (GSTimerBlock)block
{
  self = [self initWithFireDate: date
                       interval: interval
                         target: nil
                       selector: NULL
                       userInfo: nil
                        repeats: repeats];
  if (self)
    {
      ASSIGNCOPY(_block, (id)block);
    }
  return self;
}

/**
 * Create a timer which will fire after ti seconds and, if f is YES,
 * every ti seconds thereafter. On firing, invocation will be performed.<br />
 * NB. To make the timer operate, you must add it to a run loop.
 */
+ (NSTimer*) timerWithTimeInterval: (NSTimeInterval)ti
		        invocation: (NSInvocation*)invocation
			   repeats: (BOOL)f
{
  return AUTORELEASE([[self alloc] initWithFireDate: nil
					   interval: ti
					     target: invocation
					   selector: NULL
					   userInfo: nil
					    repeats: f]);
}

/**
 * Create a timer which will fire after ti seconds and, if f is YES,
 * every ti seconds thereafter. On firing, the target object will be
 * sent a message specified by selector and with the timer as its
 * argument.<br />
 * NB. To make the timer operate, you must add it to a run loop.
 */
+ (NSTimer*) timerWithTimeInterval: (NSTimeInterval)ti
			    target: (id)object
			  selector: (SEL)selector
			  userInfo: (id)info
			   repeats: (BOOL)f
{
  return AUTORELEASE([[self alloc] initWithFireDate: nil
					   interval: ti
					     target: object
					   selector: selector
					   userInfo: info
					    repeats: f]);
}

+ (NSTimer*) timerWithTimeInterval: (NSTimeInterval)ti
			   repeats: (BOOL)f
			     block: (GSTimerBlock)block
{
  return AUTORELEASE([[self alloc] initWithFireDate: nil
					   interval: ti
					    repeats: f
					      block: block]);
}

/**
 * Create a timer which will fire after ti seconds and, if f is YES,
 * every ti seconds thereafter. On firing, invocation will be performed.<br />
 * This timer will automatically be added to the current run loop and
 * will fire in the default run loop mode.
 */
+ (NSTimer*) scheduledTimerWithTimeInterval: (NSTimeInterval)ti
				 invocation: (NSInvocation*)invocation
				    repeats: (BOOL)f
{
  id t = [[self alloc] initWithFireDate: nil
			       interval: ti
				 target: invocation
			       selector: NULL
			       userInfo: nil
				repeats: f];
  [[NSRunLoop currentRunLoop] addTimer: t forMode: NSDefaultRunLoopMode];
  RELEASE(t);
  return t;
}

/**
 * Create a timer which will fire after ti seconds and, if f is YES,
 * every ti seconds thereafter. On firing, the target object will be
 * sent a message specified by selector and with the timer as its
 * argument.<br />
 * This timer will automatically be added to the current run loop and
 * will fire in the default run loop mode.
 */
+ (NSTimer*) scheduledTimerWithTimeInterval: (NSTimeInterval)ti
				     target: (id)object
				   selector: (SEL)selector
				   userInfo: (id)info
				    repeats: (BOOL)f
{
  id t = [[self alloc] initWithFireDate: nil
			       interval: ti
				 target: object
			       selector: selector
			       userInfo: info
				repeats: f];
  [[NSRunLoop currentRunLoop] addTimer: t forMode: NSDefaultRunLoopMode];
  RELEASE(t);
  return t;
}

+ (NSTimer *) scheduledTimerWithTimeInterval: (NSTimeInterval)ti
                                     repeats: (BOOL)f
                                       block: (GSTimerBlock)block
{
  id t = [[self alloc] initWithFireDate: nil
                               interval: ti
                                repeats: f
                                  block: block];
  [[NSRunLoop currentRunLoop] addTimer: t forMode: NSDefaultRunLoopMode];
  RELEASE(t);
  return t;
}

- (void) dealloc
{
  if (_invalidated == NO)
    {
      [self invalidate];
    }
  RELEASE(_date);
  [super dealloc];
}

/**
 * Fires the timer ... either performs an invocation or sends a message
 * to a target object, depending on how the timer was set up.<br />
 * If the timer is not set to repeat, it is automatically invalidated.<br />
 * Exceptions raised during firing of the timer are caught and logged.
 */
- (void) fire
{
  /* We check that we have not been invalidated before we fire.
   */
  if (NO == _invalidated)
    {
      if (_target)
        {
          id	target;

          /* We retain the target so it won't be deallocated while we are using
           * it (if this timer gets invalidated while we are firing).
           */
          target = RETAIN(_target);

          if (0 == _selector)
            {
              NS_DURING
                {
                  [(NSInvocation*)target invoke];
                }
              NS_HANDLER
                {
                  NSLog(@"*** NSTimer ignoring exception '%@' (reason '%@') "
		    @"raised during posting of timer with target %s(%s) "
		    @"and selector '%@'",
		    [localException name], [localException reason],
		    GSClassNameFromObject(target),
		    GSObjCIsInstance(target) ? "instance" : "class",
		    NSStringFromSelector([target selector]));
                }
              NS_ENDHANDLER
	    }
          else
            {
              NS_DURING
                {
		  if (_perform)
		    {
		      /* Special case ... if the flag is set to say that
		       * this is a delayed perform (see NSObject.h) we
		       * pass the user info as the argument to the selector
		       */
		      [target performSelector: _selector withObject: _info];
		    }
		  else
		    {
		      [target performSelector: _selector withObject: self];
		    }
                }
              NS_HANDLER
                {
                  NSLog(@"*** NSTimer ignoring exception '%@' (reason '%@') "
		    @"raised during posting of timer with target %p and "
		    @"selector '%@'",
		    [localException name], [localException reason], target,
		    NSStringFromSelector(_selector));
                }
              NS_ENDHANDLER
	    }
          RELEASE(target);
        }
      else if ((id)_block != nil)
        {
          GSTimerBlock	block;

          /* We retain the block so it won't be deallocated while we are
           * calling it (if this timer gets invalidated while we are firing).
           */
          block = (GSTimerBlock)RETAIN((id)_block);

          NS_DURING
            {
              CALL_NON_NULL_BLOCK(block, self);
            }
          NS_HANDLER
            {
              NSLog(@"*** NSTimer ignoring exception '%@' (reason '%@') "
                @"raised during posting of timer with block",
                [localException name], [localException reason]);
            }
          NS_ENDHANDLER
          RELEASE((id)block);
        }

      if (_repeats == NO)
        {
          [self invalidate];
        }
    }
}

/**
 * Marks the timer as invalid, causing its target/invocation and user info
 * objects to be released.<br />
 * Invalidated timers are automatically removed from the run loop when it
 * detects them.
 */
- (void) invalidate
{
  /* OPENSTEP allows this method to be called multiple times. */
  _invalidated = YES;
  if (_target != nil)
    {
      DESTROY(_target);
    }
  if (_info != nil)
    {
      DESTROY(_info);
    }
  if ((id)_block != nil)
    {
      DESTROY(_block);
    }
}

/**
 * Checks to see if the timer has been invalidated.
 */
- (BOOL) isValid
{
  if (_invalidated == NO)
    {
      return YES;
    }
  else
    {
      return NO;
    }
}

/**
 * Returns the date/time at which the timer is next due to fire.
 */
- (NSDate*) fireDate
{
  return _date;
}

/**
 * Change the fire date for the receiver.<br />
 * If the timer is scheduled in a run loop, it is moved to the position
 * matching its new fire date, so that it fires at that date.<br />
 * NB. Run loops are not thread-safe, so for a scheduled timer this
 * method must be called from the thread whose run loop the timer is
 * scheduled in.
 */
- (void) setFireDate: (NSDate*)fireDate
{
  ASSIGN(_date, fireDate);
  if (_modeMask != 0 && NO == _invalidated)
    {
      [NSRunLoop _repositionTimer: self];
    }
}

/**
 * Returns the interval between firings, or zero if the timer
 * does not repeat.
 */
- (NSTimeInterval) timeInterval
{
  return _interval;
}

/**
 * Returns the user info which was set for the timer when it was created,
 * or nil if none was set or the timer is invalid.
 */
- (id) userInfo
{
  return _info;
}

/**
 * Compares timers based on the date at which they should next fire.
 */
- (NSComparisonResult) compare: (id)anotherTimer
{
  if (anotherTimer == self)
    {
      return NSOrderedSame;
    }
  else if (anotherTimer == nil)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"nil argument for compare:"];
    }
  else
    {
      return [_date compare: ((NSTimer*)anotherTimer)->_date];
    }
  return 0;
}

@end

@implementation	NSTimer (DelayedPerform)

/* For timers which are configured to perform selectors after a delay,
 * we can cancel (invalidate the timer) either by object alone or by
 * target object in conmination with a selector and its argument.
 */
- (void) cancelPerformTarget: (id)object
                    selector: (SEL)selector
                         arg: (id)arg
{
  if (_perform && _target == object)
    {
      if (NULL == selector
	|| (_selector == selector && _info == arg))
	{
	  [self invalidate];
	}
    }
}

- (id) initWithDelay: (NSTimeInterval)delay
	      target: (id)object
	    selector: (SEL)selector
		 arg: (id)obj
{
  NSDate	*fd = [[NSDate alloc] initWithTimeIntervalSinceNow: delay];

  if (nil != (self = [self initWithFireDate: fd
				   interval: 0.0
				     target: object
				   selector: selector
				   userInfo: obj
				    repeats: NO]))
    {
      _perform = YES;
    }
  RELEASE(fd);
  return self;
}
@end

