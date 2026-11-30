/**
 * This test tests basic client side socket
 */
#import "ObjectTesting.h"
#import <Foundation/Foundation.h>
#import <Foundation/NSStream.h>

#if	defined(GS_USE_GNUTLS)
#define	SSL_SUPPORTED	GS_USE_GNUTLS
#else
#define	SSL_SUPPORTED	1 /* Assume Apple supports it */
#endif

/* How long to wait for a host outside this machine. A connection which is
 * going to work does not need 30 seconds, and a runner with no route out
 * should not spend that long finding out.
 */
#define	WAIT	10.0

static NSOutputStream *defaultOutput = nil;
static NSInputStream *defaultInput = nil;
static int byteCount = 0;

static const uint8_t *rawstring = (const uint8_t*)"GET / HTTP/1.0\r\n\r\n";
static BOOL     done = NO;

static NSString *traceMode = @"GSTLSHandshakeTraceMode";

static void
TraceStream(NSString *where, NSStream *stream, NSStreamEvent event)
{
  NSRunLoop *loop = [NSRunLoop currentRunLoop];
  NSError *error = [stream streamError];

  NSLog(@"TLS-TRACE t=%.6f %@ stream=%p event=0x%lx "
        "status=%ld mode=%@ error=%@",
        [NSDate timeIntervalSinceReferenceDate],
        where,
        stream,
        (unsigned long)event,
        (long)[stream streamStatus],
        [loop currentMode],
        error);
}

static void
RemoveStreamFromModes(NSStream *stream, NSRunLoop *loop)
{
  [stream removeFromRunLoop: loop forMode: NSDefaultRunLoopMode];
  [stream removeFromRunLoop: loop forMode: traceMode];
}

@interface Listener : NSObject
@end

@implementation Listener

- (void) stream: (NSStream *)theStream handleEvent: (NSStreamEvent)streamEvent
{
  static uint8_t buffer[4096];
  static unsigned expectWritten = 0;
  static unsigned totalWritten = 0;
  int readSize;

TraceStream(@"delegate", theStream, streamEvent);

  switch (streamEvent)
    {
    case NSStreamEventOpenCompleted: 
      {
	if (theStream == defaultOutput)
	  {
	    expectWritten = NO;
	    totalWritten = NO;
	  }
	NSLog(@"TLS-TRACE OPEN COMPLETED stream=%p", theStream);
	break;
      }
    case NSStreamEventHasSpaceAvailable: 
      {
        NSAssert(theStream==defaultOutput, @"Wrong stream for reading");
	if (0 == expectWritten)
	  {
	    expectWritten = strlen((char*)rawstring);
	  }
        if (totalWritten < expectWritten)
          {
	    NSInteger written;

	    NSLog(@"TLS-TRACE attempting application write");

	    written = [defaultOutput write: rawstring + totalWritten
				 maxLength: expectWritten - totalWritten];

	    NSLog(@"TLS-TRACE application write returned %ld error=%@",
		  (long)written, [defaultOutput streamError]);
	    if (written > 0)
	      {
		totalWritten += written;
	      }
	  }
/*
	else
	  {
            [defaultOutput close];
	    [defaultOutput removeFromRunLoop: [NSRunLoop currentRunLoop]
				     forMode: NSDefaultRunLoopMode];
	    NSLog(@"Closed %p", defaultOutput);
          }          
*/
        break;
      }
    case NSStreamEventHasBytesAvailable: 
      {
        NSAssert(theStream==defaultInput, @"Wrong stream for reading");
        readSize = [defaultInput read: buffer maxLength: 4096];
        if (readSize < 0)
          {
            // it is possible that readSize<0 but not an Error.
	    // For example would block
NSLog(@"%@", [defaultInput streamError]);
            NSAssert([defaultInput streamError]==nil, @"read error");
          }
        else if (readSize == 0)
	  {
            [defaultInput close];
	    RemoveStreamFromModes(theStream, [NSRunLoop currentRunLoop]);
	    NSLog(@"Closed %p", defaultInput);
	  }
        else
	  {
            byteCount += readSize;
	    NSLog(@"Read %d: %*.*s", readSize, readSize, readSize, buffer);
	  }
        break;
      }
    case NSStreamEventEndEncountered: 
      {
        [theStream close];
	RemoveStreamFromModes(theStream, [NSRunLoop currentRunLoop]);
        NSLog(@"Close %p", theStream);
        done = YES;
        break;
      }
    case NSStreamEventErrorOccurred:
      {
	TraceStream(@"ERROR", theStream, streamEvent);
	NSLog(@"TLS-TRACE stream error: %@", [theStream streamError]);
	done = YES;
	break;
      }
    default: 
      {
        NSAssert1(1, @"Error! code is %ld",
          (long int)[[theStream streamError] code]);
	done = YES;
        break;
      }  
    }
} 

int main()
{
  ENTER_POOL
  NSProcessInfo		*pi = [NSProcessInfo processInfo];
  NSRunLoop 		*rl;
  NSString 		*name;
  NSHost 		*host;
  Listener 		*li;
  NSDate 		*d;

  [[pi debugSet] addObject: @"NSRunLoop"];
  [[pi debugSet] addObject: @"NSStream"];
  [[pi debugSet] addObject: @"GSTLSSession"];

  rl = [NSRunLoop currentRunLoop];
  name = @"www.google.com";
  //name = @"localhost";
  host = [NSHost hostWithName: name];

  START_SET("NSStream to an external host")
  /* -hostWithName: answers a host whatever the name, so the test for a
   * machine with no route out is whether an address was found for it.
   */
  if (nil == [host address])
    {
      SKIP("no address for www.google.com, so there is no route out")
    }
  li = [[Listener new] autorelease];
  [NSStream getStreamsToHost: host port: 80
    inputStream: &defaultInput outputStream: &defaultOutput];

  [defaultInput setDelegate: li];
  [defaultOutput setDelegate: li];
  [defaultInput scheduleInRunLoop: rl forMode: NSDefaultRunLoopMode];
  [defaultOutput scheduleInRunLoop: rl forMode: NSDefaultRunLoopMode];
  [defaultInput open];
  [defaultOutput open];

  d = [NSDate dateWithTimeIntervalSinceNow: WAIT];
  while (done == NO && [d timeIntervalSinceNow] > 0.0)
    {
      [rl runMode: NSDefaultRunLoopMode beforeDate: d];
    }

  // I cannot verify the content at www.google.com,
  // so as long as it has something, that is PASSing
  PASS(byteCount>0, "read www.google.com");
  [defaultInput setDelegate: nil];
  [defaultOutput setDelegate: nil];
  END_SET("NSStream to an external host")

  START_SET("NSStream SSL")
    if (!SSL_SUPPORTED)
      SKIP("NSStream SSL functions not supported\nThe GNU TLS library was not provided when GNUstep-base was configured/built.")
    if (nil == [host address])
      SKIP("no address for www.google.com, so there is no route out")
    done = NO;
    byteCount = 0;
    defaultInput = nil;
    defaultOutput = nil;
    li = [[Listener new] autorelease];
    [NSStream getStreamsToHost: host port: 443
      inputStream: &defaultInput outputStream: &defaultOutput];

    [defaultInput setDelegate: li];
    [defaultOutput setDelegate: li];


    [defaultInput scheduleInRunLoop: rl
			    forMode: NSDefaultRunLoopMode];
    [defaultOutput scheduleInRunLoop: rl
			     forMode: NSDefaultRunLoopMode];

    /* Also schedule both streams in a second mode. */
    [defaultInput scheduleInRunLoop: rl forMode: traceMode];
    [defaultOutput scheduleInRunLoop: rl forMode: traceMode];

    [defaultInput setProperty: NSStreamSocketSecurityLevelNegotiatedSSL
		       forKey: NSStreamSocketSecurityLevelKey];
    [defaultOutput setProperty: NSStreamSocketSecurityLevelNegotiatedSSL
			forKey: NSStreamSocketSecurityLevelKey];

    [defaultInput setProperty: name forKey: GSTLSServerName];
    [defaultOutput setProperty: name forKey: GSTLSServerName];

    /* Enable per-session GnuTLS diagnostic logging. */
    [defaultInput setProperty: @"1" forKey: GSTLSDebug];
    [defaultOutput setProperty: @"1" forKey: GSTLSDebug];

    NSLog(@"TLS-TRACE opening input and output streams");

    [defaultInput open];
    [defaultOutput open];

    TraceStream(@"after-open-input", defaultInput, 0);
    TraceStream(@"after-open-output", defaultOutput, 0);


{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: WAIT];
  unsigned iteration = 0;

  while (done == NO && [deadline timeIntervalSinceNow] > 0.0)
    {
      NSString *mode;
      NSDate *slice;

      /* Alternate modes, but use short waits so that an event
       * belonging to the other mode is not starved.
       */
      mode = ((iteration++ & 1) == 0)
        ? NSDefaultRunLoopMode : traceMode;

      slice = [NSDate dateWithTimeIntervalSinceNow: 0.05];
      if ([slice compare: deadline] == NSOrderedDescending)
        {
          slice = deadline;
        }

      NSLog(@"TLS-TRACE entering run loop mode %@", mode);

      [rl runMode: mode beforeDate: slice];
    }

  NSLog(@"TLS-TRACE handshake/request wait finished "
        "done=%d bytes=%d iterations=%u",
        done, byteCount, iteration);
}


    PASS(byteCount>0, "read www.google.com https");

    RemoveStreamFromModes(defaultInput, rl);
    RemoveStreamFromModes(defaultOutput, rl);

    [defaultInput setDelegate: nil];
    [defaultOutput setDelegate: nil];
  END_SET("NSStream SSL")

  LEAVE_POOL
  return 0;
}

@end
