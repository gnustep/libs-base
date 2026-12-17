/** Interface for NSPredicate for GNUStep
   Copyright (C) 2005 Free Software Foundation, Inc.

   Written by:  Dr. H. Nikolaus Schaller
   Created: 2005
   Modifications: Fred Kiefer <FredKiefer@gmx.de>
   Date: May 2007
   Modifications: Richard Frith-Macdoanld <rfm@gnu.org>
   Date: June 2007
   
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
   */ 

#import "common.h"

#define	EXPOSE_NSComparisonPredicate_IVARS	1
#define	EXPOSE_NSCompoundPredicate_IVARS	1
#define	EXPOSE_NSExpression_IVARS	1

#import "Foundation/NSComparisonPredicate.h"
#import "Foundation/NSCompoundPredicate.h"
#import "Foundation/NSExpression.h"
#import "Foundation/NSPredicate.h"

#import "Foundation/NSArray.h"
#import "Foundation/NSDate.h"
#import "Foundation/NSHashTable.h"
#import "Foundation/NSKeyedArchiver.h"
#import "Foundation/NSDictionary.h"
#import "Foundation/NSEnumerator.h"
#import "Foundation/NSException.h"
#import "Foundation/NSInvocation.h"
#import "Foundation/NSKeyValueCoding.h"
#import "Foundation/NSMethodSignature.h"
#import "Foundation/NSNull.h"
#import "Foundation/NSScanner.h"
#import "Foundation/NSValue.h"
#import "Foundation/NSData.h"
#import "Foundation/NSOrderedSet.h"
#import "Foundation/NSURL.h"
#import "Foundation/NSUUID.h"

#import "GSPrivate.h"
#import "GSPThread.h"

// For pow()
#include <math.h>

#if     defined(HAVE_UNICODE_UREGEX_H)
#include <unicode/uregex.h>
#elif   defined(HAVE_ICU_H)
#include <icu.h>
#endif

/* Object to represent the expression beign evaluated.
 */
static NSExpression	*evaluatedObjectExpression = nil;

/* Predicates and expressions read with secure coding, which do not evaluate
 * until -allowEvaluation is sent to them.  They are held here rather than
 * flagged in an instance variable so that the public classes keep their
 * layout; the count lets evaluation skip the lock when there are none.
 */
static gs_mutex_t	evaluationLock = GS_MUTEX_INIT_STATIC;
static NSHashTable	*evaluationDisabled = 0;
static NSUInteger	evaluationDisabledCount = 0;

static void
disableEvaluation(id object)
{
  GS_MUTEX_LOCK(evaluationLock);
  if (0 == evaluationDisabled)
    {
      evaluationDisabled
	= NSCreateHashTable(NSNonOwnedPointerHashCallBacks, 0);
    }
  NSHashInsertIfAbsent(evaluationDisabled, object);
  evaluationDisabledCount = NSCountHashTable(evaluationDisabled);
  GS_MUTEX_UNLOCK(evaluationLock);
}

static void
enableEvaluation(id object)
{
  if (evaluationDisabledCount > 0)
    {
      GS_MUTEX_LOCK(evaluationLock);
      NSHashRemove(evaluationDisabled, object);
      evaluationDisabledCount = NSCountHashTable(evaluationDisabled);
      GS_MUTEX_UNLOCK(evaluationLock);
    }
}

static void
checkEvaluation(id object, NSString *kind)
{
  if (evaluationDisabledCount > 0)
    {
      BOOL	disabled;

      GS_MUTEX_LOCK(evaluationLock);
      disabled = (NSHashGet(evaluationDisabled, object) != 0);
      GS_MUTEX_UNLOCK(evaluationLock);
      if (disabled)
	{
	  [NSException raise: NSInternalInconsistencyException
		      format: @"This %@ has evaluation disabled", kind];
	}
    }
}

/* Decodes the object for key, which may be a kind of one of classes, or of
 * a class the caller of the unarchiver allowed.
 */
static id
decodeAllowing(NSCoder *coder, NSString *key, NSSet *classes)
{
  NSSet	*allowed;

  if (NO == [coder requiresSecureCoding])
    {
      return [coder decodeObjectForKey: key];
    }
  allowed = [coder allowedClasses];
  if (allowed != nil)
    {
      classes = [classes setByAddingObjectsFromSet: allowed];
    }
  return [coder decodeObjectOfClasses: classes forKey: key];
}

#define	ALLOW(...)	[NSSet setWithObjects: __VA_ARGS__, nil]

extern void     GSPropertyListMake(id,NSDictionary*,BOOL,BOOL,unsigned,id*);

@interface GSPredicateScanner : NSScanner
{
  NSEnumerator	*_args;		// Not retained.
  unsigned	_retrieved;
}

- (id) initWithString: (NSString*)format
		 args: (NSArray*)args;
- (id) nextArg;
- (BOOL) scanPredicateKeyword: (NSString *) key;
- (NSPredicate *) parse;
- (NSPredicate *) parsePredicate;
- (NSPredicate *) parseAnd;
- (NSPredicate *) parseNot;
- (NSPredicate *) parseOr;
- (NSPredicate *) parseComparison;
- (NSExpression *) parseExpression;
- (NSExpression *) parseFunctionalExpression;
- (NSExpression *) parsePowerExpression;
- (NSExpression *) parseMultiplicationExpression;
- (NSExpression *) parseAdditionExpression;
- (NSExpression *) parseBinaryExpression;
- (NSExpression *) parseSimpleExpression;
- (NSString *) parseQuotedLiteral: (unichar)quote;

@end

@interface GSTruePredicate : NSPredicate
@end

@interface GSFalsePredicate : NSPredicate
@end

@interface GSAndCompoundPredicate : NSCompoundPredicate
@end

@interface GSOrCompoundPredicate : NSCompoundPredicate
@end

@interface GSNotCompoundPredicate : NSCompoundPredicate
@end

/* The comparison a predicate makes is archived as an object of its own, as
 * OS X archives it, with a class for each family of operators.  It exists
 * for archiving alone and holds what the predicate holds.
 */
@interface GSPredicateOperator : NSObject <NSSecureCoding>
{
  @public
  NSPredicateOperatorType	_type;
  NSComparisonPredicateModifier	_modifier;
  NSUInteger			_options;
  SEL				_selector;
}
+ (id) operatorForType: (NSPredicateOperatorType)type
	      modifier: (NSComparisonPredicateModifier)modifier
	       options: (NSUInteger)options
	      selector: (SEL)selector;
@end

@interface GSComparisonPredicateOperator : GSPredicateOperator
@end

@interface GSEqualityPredicateOperator : GSPredicateOperator
@end

@interface GSMatchingPredicateOperator : GSPredicateOperator
@end

@interface GSLikePredicateOperator : GSPredicateOperator
@end

@interface GSSubstringPredicateOperator : GSPredicateOperator
@end

@interface GSInPredicateOperator : GSPredicateOperator
@end

@interface GSBetweenPredicateOperator : GSPredicateOperator
@end

@interface GSCustomPredicateOperator : GSPredicateOperator
@end

@interface NSExpression (Private)
- (id) _expressionWithSubstitutionVariables: (NSDictionary *)variables;
@end

@interface GSConstantValueExpression : NSExpression
{
  @public
  id		_obj;
  /* A constant may stand for a class rather than for a value, and the class
   * it stands for need not be one there is here, so it is kept by name.
   */
  NSString	*_className;
}
@end

@interface GSEvaluatedObjectExpression : NSExpression
@end

@interface GSVariableExpression : NSExpression
{
  @public
  NSString	*_variable;
}
@end

@interface GSKeyPathExpression : NSExpression
{
  @public
  NSString	*_keyPath;
}
@end

/* Written inside the arguments of a key path expression, which is how OS X
 * stores the key path itself.  It carries nothing else.
 */
@interface GSKeyPathSpecifierExpression : NSExpression
{
  @public
  NSString	*_keyPath;
}
@end

@interface GSBinaryExpression : NSExpression
{
  @public
  NSExpression	*_left;
  NSExpression  *_right;
}
- (NSExpression *) leftExpression;
- (NSExpression *) rightExpression;
@end

@interface GSKeyPathCompositionExpression : GSBinaryExpression
@end

@interface GSUnionSetExpression : GSBinaryExpression
@end

@interface GSIntersectSetExpression : GSBinaryExpression
@end

@interface GSMinusSetExpression : GSBinaryExpression
@end

@interface GSSubqueryExpression : NSExpression
{
  @public
  NSExpression	*_collection;
  NSString	*_variable;
  NSPredicate	*_subpredicate;
}
@end

@interface GSAggregateExpression : NSExpression
{
  @public
  id _collection;
}
@end

@interface GSFunctionExpression : NSExpression
{
  @public
  NSString		*_function;
  NSArray		*_args;
  unsigned int		_argc;
  SEL                   _selector;
  NSString              *_op;        // Not retained;
}
@end

/* Core Data declares this type, as a constant of its own; the value is
 * what an archive carries, so it is known here too.
 */
#define	GSFetchRequestExpressionType	((NSExpressionType)50)

@interface GSSelectorFunctionExpression : NSExpression
{
  @public
  NSExpression		*_target;
  NSString		*_selectorName;
  NSArray		*_args;
}
@end

@interface GSFetchExpression : NSExpression
{
  @public
  NSExpression		*_request;
  NSExpression		*_contextExpression;
  BOOL			_countOnly;
}
@end

#if OS_API_VERSION(MAC_OS_X_VERSION_10_6, GS_API_LATEST)
@interface GSBlockPredicate : NSPredicate
{
  GSBlockPredicateBlock _block;
}

- (instancetype) initWithBlock: (GSBlockPredicateBlock)block;
- (id) copyWithZone: (NSZone *)z;

@end


@interface GSBoundBlockPredicate : GSBlockPredicate
{
  GS_GENERIC_CLASS(NSDictionary,NSString*,id)* _bindings;
}
- (instancetype) initWithBlock: (GSBlockPredicateBlock)block
                      bindings: (GS_GENERIC_CLASS(NSDictionary,NSString*,id)*)bindings;
- (id) copyWithZone: (NSZone *)z;

@end
#endif

@implementation NSPredicate

+ (void) initialize
{
  if (self == [NSPredicate class])
    {
      /* An archive names a predicate and the comparison it makes the way
       * OS X does, so that one written here can be read there and the other
       * way about.
       */
      [NSKeyedArchiver setClassName: @"NSTruePredicate"
			   forClass: [GSTruePredicate class]];
      [NSKeyedArchiver setClassName: @"NSFalsePredicate"
			   forClass: [GSFalsePredicate class]];
      [NSKeyedArchiver setClassName: @"NSComparisonPredicateOperator"
			   forClass: [GSComparisonPredicateOperator class]];
      [NSKeyedArchiver setClassName: @"NSEqualityPredicateOperator"
			   forClass: [GSEqualityPredicateOperator class]];
      [NSKeyedArchiver setClassName: @"NSMatchingPredicateOperator"
			   forClass: [GSMatchingPredicateOperator class]];
      [NSKeyedArchiver setClassName: @"NSLikePredicateOperator"
			   forClass: [GSLikePredicateOperator class]];
      [NSKeyedArchiver setClassName: @"NSSubstringPredicateOperator"
			   forClass: [GSSubstringPredicateOperator class]];
      [NSKeyedArchiver setClassName: @"NSInPredicateOperator"
			   forClass: [GSInPredicateOperator class]];
      [NSKeyedArchiver setClassName: @"NSBetweenPredicateOperator"
			   forClass: [GSBetweenPredicateOperator class]];
      [NSKeyedArchiver setClassName: @"NSCustomPredicateOperator"
			   forClass: [GSCustomPredicateOperator class]];

      [NSKeyedUnarchiver setClass: [GSTruePredicate class]
		     forClassName: @"NSTruePredicate"];
      [NSKeyedUnarchiver setClass: [GSFalsePredicate class]
		     forClassName: @"NSFalsePredicate"];
      [NSKeyedUnarchiver setClass: [GSComparisonPredicateOperator class]
		     forClassName: @"NSComparisonPredicateOperator"];
      [NSKeyedUnarchiver setClass: [GSEqualityPredicateOperator class]
		     forClassName: @"NSEqualityPredicateOperator"];
      [NSKeyedUnarchiver setClass: [GSMatchingPredicateOperator class]
		     forClassName: @"NSMatchingPredicateOperator"];
      [NSKeyedUnarchiver setClass: [GSLikePredicateOperator class]
		     forClassName: @"NSLikePredicateOperator"];
      [NSKeyedUnarchiver setClass: [GSSubstringPredicateOperator class]
		     forClassName: @"NSSubstringPredicateOperator"];
      [NSKeyedUnarchiver setClass: [GSInPredicateOperator class]
		     forClassName: @"NSInPredicateOperator"];
      [NSKeyedUnarchiver setClass: [GSBetweenPredicateOperator class]
		     forClassName: @"NSBetweenPredicateOperator"];
      [NSKeyedUnarchiver setClass: [GSCustomPredicateOperator class]
		     forClassName: @"NSCustomPredicateOperator"];
    }
}

+ (NSPredicate *) predicateWithFormat: (NSString *) format, ...
{
  NSPredicate	*p;
  va_list	va;

  va_start(va, format);
  p = [self predicateWithFormat: format arguments: va];
  va_end(va);
  return p;
}

+ (NSPredicate *) predicateWithFormat: (NSString *)format
                        argumentArray: (NSArray *)args
{
  GSPredicateScanner	*s;
  NSPredicate		*p;

  s = AUTORELEASE([[GSPredicateScanner alloc] initWithString: format
							args: args]);
  p = [s parse];
  return p;
}

/* Walks a format string, consuming one typed variadic argument for each
 * conversion specification and collecting them for the scanner, which
 * substitutes them while parsing (%@ as a constant, %K as a key path).
 * Text inside quoted literals is passed over without consuming anything.
 */
static NSMutableArray *
argumentsFromFormat(NSString *format, va_list args)
{
  const char            *ptr = [format UTF8String];
  NSMutableArray        *arr = [NSMutableArray arrayWithCapacity: 10];

  while (*ptr != 0)
    {
      char      c = *ptr++;

      if (c == '%')
        {
          c = *ptr;
          switch (c)
            {
              case '%':
                ptr++;
                break;

              case 'K':
              case '@':
                {
                  id    arg = va_arg(args, id);

                  ptr++;
                  [arr addObject: (arg == nil) ? [NSNull null] : arg];
                }
                break;

              case 'c':
                ptr++;
                [arr addObject: [NSNumber numberWithChar:
                  (char)va_arg(args, NSInteger)]];
                break;

              case 'C':
                ptr++;
                [arr addObject: [NSNumber numberWithShort:
                  (short)va_arg(args, NSInteger)]];
                break;

              case 'd':
              case 'D':
              case 'i':
                ptr++;
                [arr addObject: [NSNumber numberWithInt:
                  va_arg(args, int)]];
                break;

              case 'o':
              case 'O':
              case 'u':
              case 'U':
              case 'x':
              case 'X':
                ptr++;
                [arr addObject: [NSNumber numberWithUnsignedInt:
                  va_arg(args, unsigned)]];
                break;

              case 'e':
              case 'E':
              case 'f':
              case 'g':
              case 'G':
                ptr++;
                [arr addObject: [NSNumber numberWithDouble:
                  va_arg(args, double)]];
                break;

              case 'h':
                ptr++;
                if (*ptr != 0)
                  {
                    c = *ptr;
                    if (c == 'i')
                      {
                        [arr addObject: [NSNumber numberWithShort:
                          (short)va_arg(args, NSInteger)]];
                      }
                    if (c == 'u')
                      {
                        [arr addObject: [NSNumber numberWithUnsignedShort:
                          (unsigned short)va_arg(args, NSInteger)]];
                      }
                  }
                break;

              case 'q':
                ptr++;
                if (*ptr != 0)
                  {
                    c = *ptr;
                    if (c == 'i')
                      {
                        [arr addObject: [NSNumber numberWithLongLong:
                          va_arg(args, long long)]];
                      }
                    if (c == 'u' || c == 'x' || c == 'X')
                      {
                        [arr addObject: [NSNumber numberWithUnsignedLongLong:
                          va_arg(args, unsigned long long)]];
                      }
                  }
                break;
            }
        }
      else if (c == '\'' || c == '"')
        {
          while (*ptr != 0)
            {
              char      d = *ptr++;

              if (d == '\\' && *ptr != 0)
                {
                  ptr++;
                }
              else if (d == c)
                {
                  break;
                }
            }
        }
    }
  return arr;
}

+ (NSPredicate *) predicateWithFormat: (NSString *)format
                            arguments: (va_list)args
{
  GSPredicateScanner	*s;
  NSPredicate		*p;
  NSMutableArray        *arr = argumentsFromFormat(format, args);

  s = AUTORELEASE([[GSPredicateScanner alloc] initWithString: format
							args: arr]);
  p = [s parse];
  return p;
}

+ (NSPredicate *) predicateWithValue: (BOOL)value
{
  if (value)
    {
      return AUTORELEASE([GSTruePredicate new]);
    }
  else
    {
      return AUTORELEASE([GSFalsePredicate new]);
    }
}

// we don't ever instantiate NSPredicate

- (id) copyWithZone: (NSZone *)z
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (BOOL) evaluateWithObject: (id)object
{
  [self subclassResponsibility: _cmd];
  return NO;
}

- (NSString *) description
{
  return [self predicateFormat];
}

- (NSString *) predicateFormat
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSPredicate *) predicateWithSubstitutionVariables: (NSDictionary *)variables
{
  return AUTORELEASE([self copy]);  
}

#if OS_API_VERSION(MAC_OS_X_VERSION_10_5, GS_API_LATEST)
- (BOOL) evaluateWithObject: (id)object
      substitutionVariables: (GS_GENERIC_CLASS(NSDictionary, NSString*, id)*)variables
{
  checkEvaluation(self, @"predicate");
  return [[self predicateWithSubstitutionVariables: variables]
                                evaluateWithObject: object];
}
#endif
- (Class) classForCoder
{
  return [NSPredicate class];
}

- (void) encodeWithCoder: (NSCoder *) coder
{
  // FIXME
  [self subclassResponsibility: _cmd];
}

- (id) initWithCoder: (NSCoder *) coder
{
  // FIXME
  [self subclassResponsibility: _cmd];
  return self;
}

+ (BOOL) supportsSecureCoding
{
  return YES;
}

- (id) awakeAfterUsingCoder: (NSCoder *)coder
{
  if ([coder requiresSecureCoding])
    {
      disableEvaluation(self);
    }
  return self;
}

- (void) allowEvaluation
{
  enableEvaluation(self);
}

- (void) dealloc
{
  enableEvaluation(self);
  [super dealloc];
}

#if OS_API_VERSION(MAC_OS_X_VERSION_10_6, GS_API_LATEST)
+ (NSPredicate*)predicateWithBlock: (GSBlockPredicateBlock)block
{
  return [[[GSBlockPredicate alloc] initWithBlock: block] autorelease];
}
#endif
@end

@implementation GSTruePredicate

- (BOOL) isEqual: (id)other
{
  return (self == other) || [other isKindOfClass: [GSTruePredicate class]];
}

- (NSUInteger) hash
{
  return 1;
}

- (id) copyWithZone: (NSZone *)z
{
  return RETAIN(self);
}

- (BOOL) evaluateWithObject: (id)object
{
  checkEvaluation(self, @"predicate");
  return YES;
}

- (NSString *) predicateFormat
{
  return @"TRUEPREDICATE";
}

/* A predicate of a fixed value holds nothing, so the class it is archived
 * under is all there is to write.
 */
- (Class) classForCoder
{
  return [self class];
}

- (void) encodeWithCoder: (NSCoder *)coder
{
}

- (id) initWithCoder: (NSCoder *)coder
{
  return self;
}

@end

@implementation GSFalsePredicate

- (BOOL) isEqual: (id)other
{
  return (self == other) || [other isKindOfClass: [GSFalsePredicate class]];
}

- (NSUInteger) hash
{
  return 0;
}

- (id) copyWithZone: (NSZone *)z
{
  return RETAIN(self);
}

- (BOOL) evaluateWithObject: (id)object
{
  checkEvaluation(self, @"predicate");
  return NO;
}

- (NSString *) predicateFormat
{
  return @"FALSEPREDICATE";
}

- (Class) classForCoder
{
  return [self class];
}

- (void) encodeWithCoder: (NSCoder *)coder
{
}

- (id) initWithCoder: (NSCoder *)coder
{
  return self;
}

@end

@implementation NSCompoundPredicate

- (BOOL) isEqual: (id)other
{
  NSCompoundPredicate	*o = other;

  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [NSCompoundPredicate class]])
    {
      return NO;
    }
  if ([o compoundPredicateType] != [self compoundPredicateType])
    {
      return NO;
    }
  return [[o subpredicates] isEqual: [self subpredicates]];
}

- (NSUInteger) hash
{
  return [[self subpredicates] hash] ^ (NSUInteger)[self compoundPredicateType];
}

+ (NSPredicate *) andPredicateWithSubpredicates: (NSArray *)list
{
  return AUTORELEASE([[GSAndCompoundPredicate alloc]
    initWithType: NSAndPredicateType subpredicates: list]);
}

+ (NSPredicate *) notPredicateWithSubpredicate: (NSPredicate *)predicate
{
  NSArray       *list;

  list = [NSArray arrayWithObject: predicate];
  return AUTORELEASE([[GSNotCompoundPredicate alloc] 
    initWithType: NSNotPredicateType subpredicates: list]);
}

+ (NSPredicate *) orPredicateWithSubpredicates: (NSArray *)list
{
  return AUTORELEASE([[GSOrCompoundPredicate alloc]
    initWithType: NSOrPredicateType subpredicates: list]);
}

- (NSCompoundPredicateType) compoundPredicateType
{
  return _type;
}

- (id) initWithType: (NSCompoundPredicateType)type
      subpredicates: (NSArray *)list
{
  /* The work is done by a subclass for each type, so hand back one of those
   * rather than an instance of this class, which implements nothing.
   */
  if ([self class] == [NSCompoundPredicate class])
    {
      Class	c;

      switch (type)
	{
	  case NSNotPredicateType:
	    c = [GSNotCompoundPredicate class];
	    break;
	  case NSOrPredicateType:
	    c = [GSOrCompoundPredicate class];
	    break;
	  case NSAndPredicateType:
	    c = [GSAndCompoundPredicate class];
	    break;
	  default:
	    DESTROY(self);
	    [NSException raise: NSInvalidArgumentException
			format: @"Unknown compound predicate type %lu",
	      (unsigned long)type];
	    c = Nil;
	}

      DESTROY(self);
      self = [c alloc];
    }

  if ((self = [super init]) != nil)
    {
      _type = type;
      ASSIGNCOPY(_subs, list);
    }
  return self;
}

- (void) dealloc
{
  RELEASE(_subs);
  DEALLOC
}

- (id) copyWithZone: (NSZone *)z
{
  return [[[self class] alloc] initWithType: _type subpredicates: _subs];
}

- (NSArray *) subpredicates
{
  return _subs;
}

- (NSPredicate *) predicateWithSubstitutionVariables: (NSDictionary *)variables
{
  unsigned int count = [_subs count];
  NSMutableArray *esubs = [NSMutableArray arrayWithCapacity: count];
  unsigned int i;
  NSPredicate  *p;

  for (i = 0; i < count; i++)
    {
      [esubs addObject: [[_subs objectAtIndex: i] 
                            predicateWithSubstitutionVariables: variables]];
    }

  p = [[[self class] alloc] initWithType: _type subpredicates: esubs];
  return AUTORELEASE(p);
}

- (Class) classForCoder
{
  return [NSCompoundPredicate class];
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeInt: (int)_type forKey: @"NSCompoundPredicateType"];
      [coder encodeObject: _subs forKey: @"NSSubpredicates"];
    }
  else
    {
      int	type = (int)_type;

      [coder encodeValueOfObjCType: @encode(int) at: &type];
      [coder encodeObject: _subs];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  NSCompoundPredicateType	type;
  NSArray			*subs;

  if ([coder allowsKeyedCoding])
    {
      type = (NSCompoundPredicateType)
	[coder decodeIntForKey: @"NSCompoundPredicateType"];
      subs = decodeAllowing(coder, @"NSSubpredicates",
	ALLOW([NSArray class], [NSPredicate class]));
    }
  else
    {
      int	t;

      [coder decodeValueOfObjCType: @encode(int) at: &t];
      type = (NSCompoundPredicateType)t;
      subs = [coder decodeObject];
    }

  return [self initWithType: type subpredicates: subs];
}

- (void) allowEvaluation
{
  [super allowEvaluation];
  [_subs makeObjectsPerformSelector: @selector(allowEvaluation)];
}

@end

@implementation GSAndCompoundPredicate

- (BOOL) evaluateWithObject: (id) object
{
  NSEnumerator	*e = [_subs objectEnumerator];
  NSPredicate	*p;

  checkEvaluation(self, @"predicate");
  while ((p = [e nextObject]) != nil)
    {
      if ([p evaluateWithObject: object] == NO)
        {
          return NO;  // any NO returns NO
        }
    }
  return YES;  // all are true
}

- (NSString *) predicateFormat
{
  NSString	*fmt = @"";
  NSEnumerator	*e = [_subs objectEnumerator];
  NSPredicate	*sub;
  unsigned	cnt = 0;

  if ([_subs count] == 0)
    {
      return @"TRUEPREDICATE";
    }
  while ((sub = [e nextObject]) != nil)
    {
      // when to add ()? -> if sub is compound and of type "or"
      if (cnt == 0)
        {
          fmt = [sub predicateFormat];  // first
        }
      else
        {
          if (cnt == 1
            && [[_subs objectAtIndex: 0]
              isKindOfClass: [NSCompoundPredicate class]]
            && [(NSCompoundPredicate *)[_subs objectAtIndex: 0]
              compoundPredicateType] == NSOrPredicateType)
            {
              // we need () around first OR on left side
              fmt = [NSString stringWithFormat: @"(%@)", fmt]; 
            }
          if ([sub isKindOfClass: [NSCompoundPredicate class]]
              && [(NSCompoundPredicate *) sub compoundPredicateType]
              == NSOrPredicateType)
            {
              // we need () around right OR
              fmt = [NSString stringWithFormat: @"%@ AND (%@)",
                              fmt, [sub predicateFormat]];
            }
          else
            {
              fmt = [NSString stringWithFormat: @"%@ AND %@",
                              fmt, [sub predicateFormat]];
            }
        }
      cnt++;
    }
  return fmt;
}

@end

@implementation GSOrCompoundPredicate

- (BOOL) evaluateWithObject: (id)object
{
  NSEnumerator	*e = [_subs objectEnumerator];
  NSPredicate	*p;

  checkEvaluation(self, @"predicate");
  while ((p = [e nextObject]) != nil)
    {
      if ([p evaluateWithObject: object] == YES)
        {
          return YES;  // any YES returns YES
        }
    }
  return NO;  // none is true
}

- (NSString *) predicateFormat
{
  NSString	*fmt = @"";
  NSEnumerator	*e = [_subs objectEnumerator];
  NSPredicate	*sub;

  if ([_subs count] == 0)
    {
      return @"FALSEPREDICATE";
    }
  while ((sub = [e nextObject]) != nil)
    {
      if ([fmt length] > 0)
        {
          fmt = [NSString stringWithFormat: @"%@ OR %@",
                          fmt, [sub predicateFormat]];
        }
      else
        {
          fmt = [sub predicateFormat];  // first
        }
    }
  return fmt;
}

@end

@implementation GSNotCompoundPredicate

- (BOOL) evaluateWithObject: (id)object
{
  NSPredicate *sub = [_subs objectAtIndex: 0];

  checkEvaluation(self, @"predicate");
  return ![sub evaluateWithObject: object];
}

- (NSString *) predicateFormat
{
  NSPredicate *sub = [_subs objectAtIndex: 0];

  if ([sub isKindOfClass: [NSCompoundPredicate class]]
    && [(NSCompoundPredicate *)sub compoundPredicateType]
      != NSNotPredicateType)
    {
      return [NSString stringWithFormat: @"NOT(%@)", [sub predicateFormat]];
    }
  return [NSString stringWithFormat: @"NOT %@", [sub predicateFormat]];
}

@end

@implementation GSPredicateOperator

+ (BOOL) supportsSecureCoding
{
  return YES;
}

+ (id) operatorForType: (NSPredicateOperatorType)type
	      modifier: (NSComparisonPredicateModifier)modifier
	       options: (NSUInteger)options
	      selector: (SEL)selector
{
  GSPredicateOperator	*op;
  Class			c;

  switch (type)
    {
      case NSLessThanPredicateOperatorType:
      case NSLessThanOrEqualToPredicateOperatorType:
      case NSGreaterThanPredicateOperatorType:
      case NSGreaterThanOrEqualToPredicateOperatorType:
	c = [GSComparisonPredicateOperator class];
	break;
      case NSEqualToPredicateOperatorType:
      case NSNotEqualToPredicateOperatorType:
	c = [GSEqualityPredicateOperator class];
	break;
      case NSMatchesPredicateOperatorType:
	c = [GSMatchingPredicateOperator class];
	break;
      case NSLikePredicateOperatorType:
	c = [GSLikePredicateOperator class];
	break;
      case NSBeginsWithPredicateOperatorType:
      case NSEndsWithPredicateOperatorType:
	c = [GSSubstringPredicateOperator class];
	break;
      case NSInPredicateOperatorType:
      case NSContainsPredicateOperatorType:
	c = [GSInPredicateOperator class];
	break;
      case NSBetweenPredicateOperatorType:
	c = [GSBetweenPredicateOperator class];
	break;
      case NSCustomSelectorPredicateOperatorType:
	c = [GSCustomPredicateOperator class];
	break;
      default:
	c = [GSPredicateOperator class];
	break;
    }

  op = [[c alloc] init];
  op->_type = type;
  op->_modifier = modifier;
  op->_options = options;
  op->_selector = selector;
  return AUTORELEASE(op);
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if (NO == [coder allowsKeyedCoding])
    {
      int	type = (int)_type;
      int	modifier = (int)_modifier;
      int	options = (int)_options;

      [coder encodeValueOfObjCType: @encode(int) at: &type];
      [coder encodeValueOfObjCType: @encode(int) at: &modifier];
      [coder encodeValueOfObjCType: @encode(int) at: &options];
      return;
    }

  [coder encodeInt: (int)_modifier forKey: @"NSModifier"];
  [coder encodeInt: (int)_type forKey: @"NSOperatorType"];

  /* What else is written depends on the family the operator belongs to,
   * as it does on OS X.
   */
  switch (_type)
    {
      case NSLessThanPredicateOperatorType:
      case NSLessThanOrEqualToPredicateOperatorType:
      case NSGreaterThanPredicateOperatorType:
      case NSGreaterThanOrEqualToPredicateOperatorType:
	[coder encodeInt: (int)_options forKey: @"NSOptions"];
	[coder encodeInt: 0 forKey: @"NSVariant"];
	break;
      case NSEqualToPredicateOperatorType:
      case NSNotEqualToPredicateOperatorType:
	[coder encodeInt:
	  (NSNotEqualToPredicateOperatorType == _type) ? 1 : 0
		  forKey: @"NSNegate"];
	[coder encodeInt: (int)_options forKey: @"NSOptions"];
	break;
      case NSBeginsWithPredicateOperatorType:
      case NSEndsWithPredicateOperatorType:
	[coder encodeInt: (int)_options forKey: @"NSFlags"];
	[coder encodeInt:
	  (NSEndsWithPredicateOperatorType == _type) ? 1 : 0
		  forKey: @"NSPosition"];
	break;
      case NSMatchesPredicateOperatorType:
      case NSLikePredicateOperatorType:
      case NSInPredicateOperatorType:
      case NSContainsPredicateOperatorType:
	[coder encodeInt: (int)_options forKey: @"NSFlags"];
	break;
      case NSCustomSelectorPredicateOperatorType:
	[coder encodeObject: NSStringFromSelector(_selector)
		     forKey: @"NSSelectorName"];
	break;
      default:
	break;
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  if ((self = [super init]) == nil)
    {
      return nil;
    }

  if (NO == [coder allowsKeyedCoding])
    {
      int	type;
      int	modifier;
      int	options;

      [coder decodeValueOfObjCType: @encode(int) at: &type];
      [coder decodeValueOfObjCType: @encode(int) at: &modifier];
      [coder decodeValueOfObjCType: @encode(int) at: &options];
      _type = (NSPredicateOperatorType)type;
      _modifier = (NSComparisonPredicateModifier)modifier;
      _options = (NSUInteger)options;
      return self;
    }

  _type = (NSPredicateOperatorType)[coder decodeIntForKey: @"NSOperatorType"];
  _modifier
    = (NSComparisonPredicateModifier)[coder decodeIntForKey: @"NSModifier"];
  /* The options are written under one name or the other, depending on the
   * family.
   */
  if ([coder containsValueForKey: @"NSOptions"])
    {
      _options = (NSUInteger)[coder decodeIntForKey: @"NSOptions"];
    }
  else
    {
      _options = (NSUInteger)[coder decodeIntForKey: @"NSFlags"];
    }
  if ([coder containsValueForKey: @"NSSelectorName"])
    {
      _selector = NSSelectorFromString(decodeAllowing(coder,
	@"NSSelectorName", ALLOW([NSString class])));
    }

  return self;
}

@end

@implementation GSComparisonPredicateOperator
@end

@implementation GSEqualityPredicateOperator
@end

@implementation GSMatchingPredicateOperator
@end

@implementation GSLikePredicateOperator
@end

@implementation GSSubstringPredicateOperator
@end

@implementation GSInPredicateOperator
@end

@implementation GSBetweenPredicateOperator
@end

@implementation GSCustomPredicateOperator
@end

@implementation NSComparisonPredicate

- (BOOL) isEqual: (id)other
{
  NSComparisonPredicate	*o = other;

  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [NSComparisonPredicate class]])
    {
      return NO;
    }
  if ([o comparisonPredicateModifier] != [self comparisonPredicateModifier]
    || [o predicateOperatorType] != [self predicateOperatorType]
    || [o options] != [self options])
    {
      return NO;
    }
  if (NSCustomSelectorPredicateOperatorType == [self predicateOperatorType]
    && NO == sel_isEqual([o customSelector], [self customSelector]))
    {
      return NO;
    }
  return [[o leftExpression] isEqual: [self leftExpression]]
    && [[o rightExpression] isEqual: [self rightExpression]];
}

- (NSUInteger) hash
{
  return [[self leftExpression] hash] ^ [[self rightExpression] hash]
    ^ (NSUInteger)[self predicateOperatorType];
}

+ (NSPredicate *) predicateWithLeftExpression: (NSExpression *)left
                              rightExpression: (NSExpression *)right
                               customSelector: (SEL) sel
{
  return AUTORELEASE([[self alloc] initWithLeftExpression: left
                                          rightExpression: right 
                                           customSelector: sel]);
}

+ (NSPredicate *) predicateWithLeftExpression: (NSExpression *)left
                              rightExpression: (NSExpression *)right
                                     modifier: (NSComparisonPredicateModifier)modifier
                                         type: (NSPredicateOperatorType)type
                                      options: (NSUInteger)opts
{
  return AUTORELEASE([[self alloc] initWithLeftExpression: left 
                                          rightExpression: right
                                                 modifier: modifier 
                                                     type: type 
                                                  options: opts]);
}

- (NSPredicate *) initWithLeftExpression: (NSExpression *)left
                         rightExpression: (NSExpression *)right
                          customSelector: (SEL)sel
{
  if ((self = [super init]) != nil)
    {
      ASSIGN(_left, left);
      ASSIGN(_right, right);
      _selector = sel;
      _type = NSCustomSelectorPredicateOperatorType;
    }
  return self;
}

- (id) initWithLeftExpression: (NSExpression *)left
              rightExpression: (NSExpression *)right
                     modifier: (NSComparisonPredicateModifier)modifier
                         type: (NSPredicateOperatorType)type
                      options: (NSUInteger)opts
{
  if ((self = [super init]) != nil)
    {
      ASSIGN(_left, left);
      ASSIGN(_right, right);
      _modifier = modifier;
      _type = type;
      _options = opts;
    }
  return self;
}

- (void) dealloc;
{
  RELEASE(_left);
  RELEASE(_right);
  DEALLOC
}

- (NSComparisonPredicateModifier) comparisonPredicateModifier
{
  return _modifier;
}

- (SEL) customSelector
{
  return _selector;
}

- (NSExpression *) leftExpression
{
  return _left;
}

- (NSUInteger) options
{
  return _options;
}

- (NSPredicateOperatorType) predicateOperatorType
{
  return _type;
}

- (NSExpression *) rightExpression
{
  return _right;
}

- (NSString *) predicateFormat
{
  NSString	*modi = @"";
  NSString	*comp = @"?comparison?";
  NSString	*opt = @"";

  switch (_modifier)
    {
      case NSDirectPredicateModifier:
        break;
      case NSAnyPredicateModifier:
        modi = @"ANY "; 
        break;
      case NSAllPredicateModifier:
        modi = @"ALL"; 
        break;
      default:
        modi = @"?modifier?";
        break;
    }
  switch (_type)
    {
      case NSLessThanPredicateOperatorType:
        comp = @"<";
        break;
      case NSLessThanOrEqualToPredicateOperatorType:
        comp = @"<=";
        break;
      case NSGreaterThanPredicateOperatorType:
        comp = @">";
        break;
      case NSGreaterThanOrEqualToPredicateOperatorType:
        comp = @">=";
        break;
      case NSEqualToPredicateOperatorType:
        comp = @"=";
        break;
      case NSNotEqualToPredicateOperatorType:
        comp = @"!=";
        break;
      case NSMatchesPredicateOperatorType:
        comp = @"MATCHES";
        break;
      case NSLikePredicateOperatorType:
        comp = @"LIKE";
        break;
      case NSBeginsWithPredicateOperatorType:
        comp = @"BEGINSWITH";
        break;
      case NSEndsWithPredicateOperatorType:
        comp = @"ENDSWITH";
        break;
      case NSInPredicateOperatorType:
        comp = @"IN";
        break;
      case NSCustomSelectorPredicateOperatorType: 
        comp = NSStringFromSelector(_selector);
        break;
      case NSContainsPredicateOperatorType: 
        comp = @"CONTAINS";
        break;
      case NSBetweenPredicateOperatorType: 
        comp = @"BETWEEN";
        break;
    }
  switch (_options)
    {
      case NSCaseInsensitivePredicateOption:
        opt = @"[c]";
        break;
      case NSDiacriticInsensitivePredicateOption:
        opt = @"[d]";
        break;
      case NSCaseInsensitivePredicateOption
        | NSDiacriticInsensitivePredicateOption:
        opt = @"[cd]";
        break;
      default:
        //opt = @"[?options?]";
        break;
    }
  return [NSString stringWithFormat: @"%@%@ %@%@ %@",
           modi, _left, comp, opt, _right];
}

- (NSPredicate *) predicateWithSubstitutionVariables: (NSDictionary *)variables
{
  NSExpression *left;
  NSExpression *right;
   
  left = [_left _expressionWithSubstitutionVariables: variables];
  right = [_right _expressionWithSubstitutionVariables: variables];
  if (_type == NSCustomSelectorPredicateOperatorType)
    {
      return [NSComparisonPredicate predicateWithLeftExpression: left 
                                                rightExpression: right 
                                                 customSelector: _selector];
    }
  else
    {
      return [NSComparisonPredicate predicateWithLeftExpression: left 
                                                rightExpression: right 
                                                       modifier: _modifier 
                                                           type: _type 
                                                        options: _options];
    }
}

#if	GS_USE_ICU == 1
/* A LIKE pattern as a regular expression: '*' is any run of characters,
 * '?' any one character, a backslash makes the next character literal,
 * and every other character stands for itself.
 */
static NSString *
GSRegexForLikePattern(NSString *pattern)
{
  NSUInteger		length = [pattern length];
  NSMutableString	*regex = [NSMutableString stringWithCapacity: length * 2];
  NSUInteger		i;

  for (i = 0; i < length; i++)
    {
      unichar	c = [pattern characterAtIndex: i];

      if (c == '*')
	{
	  [regex appendString: @".*"];
	  continue;
	}
      if (c == '?')
	{
	  [regex appendString: @"."];
	  continue;
	}
      if (c == '\\' && i + 1 < length)
	{
	  c = [pattern characterAtIndex: ++i];
	}
      if (c < 128 && !isalnum(c))
	{
	  [regex appendString: @"\\"];
	}
      [regex appendFormat: @"%C", c];
    }
  return regex;
}

static BOOL
GSICUStringMatchesRegex(NSString *string, NSString *regex, NSStringCompareOptions opts)
{
  BOOL result = NO;
  UErrorCode error = 0;
  uint32_t flags = 0;
  NSUInteger stringLength = [string length];
  NSUInteger regexLength = [regex length];
  unichar *stringBuffer;
  unichar *regexBuffer;
  URegularExpression *icuregex = NULL;  

  stringBuffer = malloc(stringLength * sizeof(unichar));
  if (NULL == stringBuffer) { return NO; }
  regexBuffer = malloc(regexLength * sizeof(unichar));
  if (NULL == regexBuffer) { free(stringBuffer); return NO; }

  [string getCharacters: stringBuffer range: NSMakeRange(0, stringLength)];
  [regex getCharacters: regexBuffer range: NSMakeRange(0, regexLength)];

  flags |= UREGEX_DOTALL; // . is supposed to recognize newlines
  flags |= UREGEX_MULTILINE; // and ^ and $ the start and end of each line
  if ((opts & NSCaseInsensitiveSearch) != 0) { flags |= UREGEX_CASE_INSENSITIVE; }

  icuregex = uregex_open(regexBuffer, regexLength, flags, NULL, &error);
  if (icuregex != NULL && U_SUCCESS(error))
    {
      uregex_setText(icuregex, stringBuffer, stringLength, &error);
      result = uregex_matches(icuregex, 0, &error);
    }
  uregex_close(icuregex);

  free(stringBuffer);
  free(regexBuffer);

  return result;
}
#endif

- (BOOL) _evaluateLeftValue: (id)leftResult
		 rightValue: (id)rightResult
		     object: (id)object
{
  unsigned compareOptions = 0;
  BOOL leftIsNil;
  BOOL rightIsNil;
  Class constantValueClass;
  

  leftIsNil = (leftResult == nil || [leftResult isEqual: [NSNull null]]);
  rightIsNil = (rightResult == nil || [rightResult isEqual: [NSNull null]]);
  if (leftIsNil || rightIsNil)
    {
      if (leftIsNil == rightIsNil)
        {
          /* Both of the values are nil.
           * The result is YES if equality is requested.
           */
          if (NSEqualToPredicateOperatorType == _type
            || NSLessThanOrEqualToPredicateOperatorType == _type
            || NSGreaterThanOrEqualToPredicateOperatorType == _type)
            {
              return YES;
            }
        }
      else if (NSNotEqualToPredicateOperatorType == _type)
        {
          /* One, but not both of the values are nil.
           * The result is YES if inequality is requested.
           */
          return YES;
        }
      return NO;
    }

  // Change predicate options into string options.
  if (_options & NSDiacriticInsensitivePredicateOption)
    {
      compareOptions |= NSDiacriticInsensitiveSearch;
    }
  else
    {
      compareOptions |= NSLiteralSearch;
    }
  if (_options & NSCaseInsensitivePredicateOption)
    {
      compareOptions |= NSCaseInsensitiveSearch;
    }

  /* If the left or right result is a constant value expression, we need to
   * extract the constant value from it.
   */
  constantValueClass = [GSConstantValueExpression class];
  if ([leftResult isKindOfClass: constantValueClass])
    {
      leftResult = [(GSConstantValueExpression *)leftResult constantValue];
    }
  if ([rightResult isKindOfClass: constantValueClass])
    {
      rightResult = [(GSConstantValueExpression *)rightResult constantValue];
    }

  /* We are assuming that the API is stable and enumeration values
   * won't change. This covers:
   * - NSLessThanPredicateOperatorType = 0,
   * - NSLessThanOrEqualToPredicateOperatorType = 1,
   * - NSGreaterThanPredicateOperatorType = 2,
   * - NSGreaterThanOrEqualToPredicateOperatorType = 3
   */
  if (_type < NSEqualToPredicateOperatorType)
    {
      NSComparisonResult comparisonResult;
      Class              stringClass;

      stringClass = [NSString class];

      /* We first check if the left and right result are strings.
       * If this is not the case, check if we can do a comparison with
       * doubleValue: (Mainly useful as a shortcut for expressions like
       * "abc" == 3
       */
      if ([leftResult isKindOfClass:stringClass] &&
          [rightResult isKindOfClass:stringClass])
        {
          if (0 == _options)
            {
              comparisonResult = [leftResult compare: rightResult];
            }
          else
            {
              comparisonResult = [leftResult compare: rightResult
                                             options: compareOptions];
            }
        }
      else if ([leftResult respondsToSelector:@selector(compare:)]
        && [leftResult methodForSelector: @selector(compare:)]
          != [NSObject instanceMethodForSelector: @selector(compare:)])
        {
          // Attempt a comparison
          comparisonResult = [leftResult compare:rightResult];
        }
      else
        {
          // We can't compare these objects
          [NSException raise:NSInvalidArgumentException
                      format:@"Cannot compare objects of type %@ and %@",
                             NSStringFromClass([leftResult class]),
                             NSStringFromClass([rightResult class])];
          return NO;
        }

      switch (_type)
        {
          case NSLessThanPredicateOperatorType:
          {
            return (comparisonResult == NSOrderedAscending) ? YES : NO;
          }
          case NSLessThanOrEqualToPredicateOperatorType:
          {
            /* True if left value is less then (NSOrderedAscending) or equal
             * (NSOrderedSame) */
            return (comparisonResult != NSOrderedDescending) ? YES : NO;
          }
          case NSGreaterThanPredicateOperatorType:
          {
            return (comparisonResult == NSOrderedDescending) ? YES : NO;
          }
          case NSGreaterThanOrEqualToPredicateOperatorType:
          {
            return (comparisonResult != NSOrderedAscending) ? YES : NO;
          }
        default: // This should never happen
          return NO;
        }
    }

  /* Handle remaining cases */
  switch (_type)
    {
      case NSEqualToPredicateOperatorType:
      case NSNotEqualToPredicateOperatorType:
	{
	  BOOL	equal;

	  if ((_options & (NSCaseInsensitivePredicateOption
	    | NSDiacriticInsensitivePredicateOption))
	    && [leftResult isKindOfClass: [NSString class]]
	    && [rightResult isKindOfClass: [NSString class]])
	    {
	      equal = ([leftResult compare: rightResult
				   options: compareOptions] == NSOrderedSame);
	    }
	  else
	    {
	      equal = [leftResult isEqual: rightResult];
	    }

	  return (NSEqualToPredicateOperatorType == _type) ? equal : !equal;
	}
      case NSMatchesPredicateOperatorType:
#if	GS_USE_ICU == 1
	return GSICUStringMatchesRegex(leftResult, rightResult, compareOptions);
#else
	return [leftResult compare: rightResult options: compareOptions]
	  == NSOrderedSame ? YES : NO;
#endif
      case NSLikePredicateOperatorType:
#if	GS_USE_ICU == 1
	return GSICUStringMatchesRegex(leftResult,
	  GSRegexForLikePattern(rightResult), compareOptions);
#else
	return [leftResult compare: rightResult options: compareOptions]
	  == NSOrderedSame ? YES : NO;
#endif
      case NSBeginsWithPredicateOperatorType:
	{
	  NSRange	range;
          NSUInteger    ll = [leftResult length];
          NSUInteger    rl = [rightResult length];

	  if (rl > ll)
	    {
	      return NO;
	    }
	  range = NSMakeRange(0, rl);
	  return ([leftResult compare: rightResult
			      options: compareOptions
				range: range] == NSOrderedSame ? YES : NO);
	}
      case NSEndsWithPredicateOperatorType:
	{
	  NSRange	range;
          NSUInteger    ll = [leftResult length];
          NSUInteger    rl = [rightResult length];

          if (ll < rl)
            {
              return NO;
            }
	  range = NSMakeRange(ll - rl, rl);
	  return ([leftResult compare: rightResult
			      options: compareOptions
				range: range] == NSOrderedSame ? YES : NO);
	}
      case NSContainsPredicateOperatorType:
	/* The mirror of IN: the left hand side is the collection, or the
	 * string, and the right hand side is what it has to hold.
	 */
	if (![leftResult isKindOfClass: [NSString class]])
	  {
	    NSEnumerator *e;
	    id value;

	    if (![leftResult respondsToSelector: @selector(objectEnumerator)])
	      {
		[NSException raise: NSInvalidArgumentException
			    format: @"The left hand side for a CONTAINS "
		  @"operator must be a collection"];
	      }

	    e = [leftResult objectEnumerator];
	    while ((value = [e nextObject]))
	      {
		if ([value isEqual: rightResult])
		  return YES;
	      }

	    return NO;
	  }
	return ([leftResult rangeOfString: rightResult
				  options: compareOptions].location
	  != NSNotFound ? YES : NO);
      case NSInPredicateOperatorType:
	/* Handle special case where rightResult is a collection
	 * and leftResult an element of it.
	 */
	if (![rightResult isKindOfClass: [NSString class]])
	  {
	    NSEnumerator *e;
	    id value;

	    if (![rightResult respondsToSelector: @selector(objectEnumerator)])
	      {
		[NSException raise: NSInvalidArgumentException 
			    format: @"The right hand side for an IN operator "
		  @"must be a collection"];
	      }

	    e = [rightResult objectEnumerator];
	    while ((value = [e nextObject]))
	      {
		if ([value isEqual: leftResult]) 
		  return YES;		
	      }

	    return NO;
	  }
	return ([rightResult rangeOfString: leftResult
				   options: compareOptions].location
	  != NSNotFound ? YES : NO);
      case NSCustomSelectorPredicateOperatorType:
	{
	  BOOL (*function)(id,SEL,id)
            = (BOOL (*)(id,SEL,id))[leftResult methodForSelector: _selector];
	  return function(leftResult, _selector, rightResult);
	}
      default:
	return NO;
    }
}

- (BOOL) evaluateWithObject: (id)object
{
  id leftValue;
  id rightValue;

  checkEvaluation(self, @"predicate");
  leftValue = [_left expressionValueWithObject: object context: nil];
  rightValue = [_right expressionValueWithObject: object context: nil];

  if (_modifier == NSDirectPredicateModifier)
    {
      return [self _evaluateLeftValue: leftValue
			   rightValue: rightValue
			       object: object];
    }
  else
    {		
      BOOL result = (_modifier == NSAllPredicateModifier);
      NSEnumerator *e;
      id value;

      if (leftValue != nil
        && ![leftValue respondsToSelector: @selector(objectEnumerator)])
        {
          [NSException raise: NSInvalidArgumentException 
                      format: @"The left hand side for an ALL or ANY operator must be a collection"];
        }

      e = [leftValue objectEnumerator];
      while ((value = [e nextObject]))
        {
          BOOL eval = [self _evaluateLeftValue: value
				    rightValue: rightValue
					object: object];
          if (eval != result) 
            return eval;		
        }

      return result;
    }
}

- (id) copyWithZone: (NSZone *)z
{
  NSComparisonPredicate *copy;

  copy = (NSComparisonPredicate *)NSCopyObject(self, 0, z);
  copy->_left = [_left copyWithZone: z];
  copy->_right = [_right copyWithZone: z];
  return copy;
}

- (Class) classForCoder
{
  return [NSComparisonPredicate class];
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeObject: _left forKey: @"NSLeftExpression"];
      [coder encodeObject: _right forKey: @"NSRightExpression"];
      [coder encodeObject: [GSPredicateOperator operatorForType: _type
						       modifier: _modifier
							options: _options
						       selector: _selector]
		   forKey: @"NSPredicateOperator"];
    }
  else
    {
      int	type = (int)_type;
      int	modifier = (int)_modifier;
      int	options = (int)_options;

      [coder encodeObject: _left];
      [coder encodeObject: _right];
      [coder encodeValueOfObjCType: @encode(int) at: &type];
      [coder encodeValueOfObjCType: @encode(int) at: &modifier];
      [coder encodeValueOfObjCType: @encode(int) at: &options];
      [coder encodeObject: NSStringFromSelector(_selector)];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  NSExpression			*left;
  NSExpression			*right;
  NSPredicateOperatorType	type;
  NSComparisonPredicateModifier	modifier;
  NSUInteger			options;
  SEL				selector;

  if ([coder allowsKeyedCoding])
    {
      GSPredicateOperator	*op;

      left = decodeAllowing(coder, @"NSLeftExpression",
	ALLOW([NSExpression class]));
      right = decodeAllowing(coder, @"NSRightExpression",
	ALLOW([NSExpression class]));
      op = decodeAllowing(coder, @"NSPredicateOperator",
	ALLOW([GSPredicateOperator class]));
      if (NO == [op isKindOfClass: [GSPredicateOperator class]])
	{
	  DESTROY(self);
	  [NSException raise: NSInvalidArgumentException
		      format: @"decoding a comparison predicate without the"
	    @" comparison it makes"];
	  return nil;
	}
      type = op->_type;
      modifier = op->_modifier;
      options = op->_options;
      selector = op->_selector;
    }
  else
    {
      int	t;
      int	m;
      int	o;

      left = [coder decodeObject];
      right = [coder decodeObject];
      [coder decodeValueOfObjCType: @encode(int) at: &t];
      [coder decodeValueOfObjCType: @encode(int) at: &m];
      [coder decodeValueOfObjCType: @encode(int) at: &o];
      type = (NSPredicateOperatorType)t;
      modifier = (NSComparisonPredicateModifier)m;
      options = (NSUInteger)o;
      selector = NSSelectorFromString([coder decodeObject]);
    }

  if (NSCustomSelectorPredicateOperatorType == type)
    {
      return [self initWithLeftExpression: left
			  rightExpression: right
			   customSelector: selector];
    }
  return [self initWithLeftExpression: left
		      rightExpression: right
			     modifier: modifier
				 type: type
			      options: options];
}

- (void) allowEvaluation
{
  [super allowEvaluation];
  [_left allowEvaluation];
  [_right allowEvaluation];
}

@end



@implementation NSExpression

+ (void) initialize
{
  if (self == [NSExpression class] && nil == evaluatedObjectExpression)
    {
      evaluatedObjectExpression = [[GSEvaluatedObjectExpression alloc]
	initWithExpressionType: NSEvaluatedObjectExpressionType];

      /* An archive names the kinds of expression the way OS X does, so that
       * one written here can be read there and the other way about.
       */
      [NSKeyedArchiver setClassName: @"NSConstantValueExpression"
			   forClass: [GSConstantValueExpression class]];
      [NSKeyedArchiver setClassName: @"NSSelfExpression"
			   forClass: [GSEvaluatedObjectExpression class]];
      [NSKeyedArchiver setClassName: @"NSVariableExpression"
			   forClass: [GSVariableExpression class]];
      [NSKeyedArchiver setClassName: @"NSKeyPathExpression"
			   forClass: [GSKeyPathExpression class]];
      [NSKeyedArchiver setClassName: @"NSKeyPathExpression"
			   forClass: [GSKeyPathCompositionExpression class]];
      [NSKeyedArchiver setClassName: @"NSKeyPathSpecifierExpression"
			   forClass: [GSKeyPathSpecifierExpression class]];
      [NSKeyedArchiver setClassName: @"NSFunctionExpression"
			   forClass: [GSFunctionExpression class]];
      [NSKeyedArchiver setClassName: @"NSAggregateExpression"
			   forClass: [GSAggregateExpression class]];
      [NSKeyedArchiver setClassName: @"NSSubqueryExpression"
			   forClass: [GSSubqueryExpression class]];
      [NSKeyedArchiver setClassName: @"NSFetchRequestExpression"
			   forClass: [GSFetchExpression class]];

      [NSKeyedUnarchiver setClass: [GSSubqueryExpression class]
		     forClassName: @"NSSubqueryExpression"];
      [NSKeyedUnarchiver setClass: [GSConstantValueExpression class]
		     forClassName: @"NSConstantValueExpression"];
      [NSKeyedUnarchiver setClass: [GSEvaluatedObjectExpression class]
		     forClassName: @"NSSelfExpression"];
      [NSKeyedUnarchiver setClass: [GSVariableExpression class]
		     forClassName: @"NSVariableExpression"];
      [NSKeyedUnarchiver setClass: [GSKeyPathExpression class]
		     forClassName: @"NSKeyPathExpression"];
      [NSKeyedUnarchiver setClass: [GSKeyPathSpecifierExpression class]
		     forClassName: @"NSKeyPathSpecifierExpression"];
      [NSKeyedUnarchiver setClass: [GSFunctionExpression class]
		     forClassName: @"NSFunctionExpression"];
      [NSKeyedUnarchiver setClass: [GSAggregateExpression class]
		     forClassName: @"NSAggregateExpression"];
      [NSKeyedUnarchiver setClass: [GSFetchExpression class]
		     forClassName: @"NSFetchRequestExpression"];
    }
}

/* Two expressions of a kind that holds nothing further, such as the one
 * standing for the object being evaluated, are the same expression.  The
 * kinds that do hold something compare it themselves.
 */
- (BOOL) isEqual: (id)other
{
  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [NSExpression class]])
    {
      return NO;
    }
  if ([other class] != [self class])
    {
      return NO;
    }
  return ([(NSExpression *)other expressionType] == [self expressionType]);
}

- (NSUInteger) hash
{
  return (NSUInteger)[self expressionType];
}

+ (NSExpression *) expressionForConstantValue: (id)obj
{
  GSConstantValueExpression *e;

  e = AUTORELEASE([[GSConstantValueExpression alloc] 
    initWithExpressionType: NSConstantValueExpressionType]);
  ASSIGN(e->_obj, obj);
  return e;
}

+ (NSExpression *) expressionForEvaluatedObject
{
  return evaluatedObjectExpression;
}

+ (NSExpression *) expressionForFunction: (NSString *)name
                               arguments: (NSArray *)args
{
  GSFunctionExpression	*e;
  NSString		*s;
  NSString		*implementation = name;

  e = AUTORELEASE([[GSFunctionExpression alloc]
    initWithExpressionType: NSFunctionExpressionType]);

  /* The arithmetic operators are functions with two-part names on OS X. */
  if ([name isEqualToString: @"add:to:"])
    {
      implementation = @"_add";
    }
  else if ([name isEqualToString: @"from:subtract:"])
    {
      implementation = @"_sub";
    }
  else if ([name isEqualToString: @"multiply:by:"])
    {
      implementation = @"_mul";
    }
  else if ([name isEqualToString: @"divide:by:"])
    {
      implementation = @"_div";
    }
  else if ([name isEqualToString: @"raise:toPower:"])
    {
      implementation = @"_pow";
    }
  else if ([name isEqualToString: @"modulus:by:"])
    {
      implementation = @"_mod";
    }
  /* A function is named with its trailing colon on OS X, as in 'sum:', and
   * without one here, as in 'sum'.  Take either.
   */
  else if ([implementation hasSuffix: @":"])
    {
      implementation
	= [implementation substringToIndex: [implementation length] - 1];
    }

  /* Two of them are implemented here under another name. */
  if ([implementation isEqualToString: @"average"])
    {
      implementation = @"avg";
    }
  else if ([implementation isEqualToString: @"castObject:toType"])
    {
      implementation = @"CAST";
    }

  s = [NSString stringWithFormat: @"_eval_%@:", implementation];
  e->_selector = NSSelectorFromString(s);
  if (![e respondsToSelector: e->_selector])
    {
      [NSException raise: NSInvalidArgumentException
                   format: @"Unknown function implementation: %@", name];
    }
  ASSIGN(e->_function, name);
  e->_argc = [args count];
  ASSIGN(e->_args, args);
  if ([implementation isEqualToString: @"_add"]) e->_op = @"+";
  else if ([implementation isEqualToString: @"_sub"]) e->_op = @"-";
  else if ([implementation isEqualToString: @"_mul"]) e->_op = @"*";
  else if ([implementation isEqualToString: @"_div"]) e->_op = @"/";
  else if ([implementation isEqualToString: @"_pow"]) e->_op = @"**";
  return e;
}

+ (NSExpression *) expressionForFunction: (NSExpression *)target
			    selectorName: (NSString *)name
			       arguments: (NSArray *)parameters
{
  GSSelectorFunctionExpression	*e;

  if (nil == target || nil == name)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"expressionForFunction:selectorName:arguments:"
	@" needs a target and a selector name"];
    }
  e = AUTORELEASE([[GSSelectorFunctionExpression alloc]
    initWithExpressionType: NSFunctionExpressionType]);
  ASSIGN(e->_target, target);
  ASSIGN(e->_selectorName, name);
  ASSIGN(e->_args, (nil == parameters) ? (NSArray *)[NSArray array] : parameters);
  return e;
}

+ (NSExpression *) expressionForFetch: (NSExpression *)fetch
			      context: (NSExpression *)context
			    countOnly: (BOOL)countFlag
{
  GSFetchExpression	*e;

  e = AUTORELEASE([[GSFetchExpression alloc]
    initWithExpressionType: GSFetchRequestExpressionType]);
  ASSIGN(e->_request, fetch);
  ASSIGN(e->_contextExpression, context);
  e->_countOnly = countFlag;
  return e;
}

+ (NSExpression *) expressionForKeyPath: (NSString *)path
{
  GSKeyPathExpression *e;

  if (![path isKindOfClass: [NSString class]])
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"Keypath is not NSString: %@", path];
    }
  e = AUTORELEASE([[GSKeyPathExpression alloc] 
    initWithExpressionType: NSKeyPathExpressionType]);
  ASSIGN(e->_keyPath, path);
  return e;
}

+ (NSExpression *) expressionForKeyPathCompositionWithLeft: (NSExpression*)left
						     right: (NSExpression*)right
{
  GSKeyPathCompositionExpression *e;

  e = AUTORELEASE([[GSKeyPathCompositionExpression alloc] 
    initWithExpressionType: NSKeyPathCompositionExpressionType]);
  ASSIGN(e->_left, left);
  ASSIGN(e->_right, right);
  return e;
}

+ (NSExpression *) expressionForVariable: (NSString *)string
{
  GSVariableExpression *e;

  e = AUTORELEASE([[GSVariableExpression alloc] 
    initWithExpressionType: NSVariableExpressionType]);
  ASSIGN(e->_variable, string);
  return e;
}

// 10.5 methods...
+ (NSExpression *) expressionForIntersectSet: (NSExpression *)left
                                        with: (NSExpression *)right
{
  GSIntersectSetExpression *e;

  e = AUTORELEASE([[GSIntersectSetExpression alloc]
    initWithExpressionType: NSIntersectSetExpressionType]);
  ASSIGN(e->_left, left);
  ASSIGN(e->_right, right);
  
  return e;
}

+ (NSExpression *) expressionForAggregate: (NSArray *)subExpressions
{
  GSAggregateExpression *e;

  e = AUTORELEASE([[GSAggregateExpression alloc]
    initWithExpressionType: NSAggregateExpressionType]);
  ASSIGN(e->_collection, [NSSet setWithArray: subExpressions]);
  
  return e;
}

+ (NSExpression *) expressionForUnionSet: (NSExpression *)left
                                    with: (NSExpression *)right
{
  GSUnionSetExpression *e;

  e = AUTORELEASE([[GSUnionSetExpression alloc]
    initWithExpressionType: NSUnionSetExpressionType]);
  ASSIGN(e->_left, left);
  ASSIGN(e->_right, right);
  
  return e;
}

+ (NSExpression *) expressionForMinusSet: (NSExpression *)left
                                    with: (NSExpression *)right
{
  GSMinusSetExpression *e;

  e = AUTORELEASE([[GSMinusSetExpression alloc]
    initWithExpressionType: NSMinusSetExpressionType]);
  ASSIGN(e->_left, left);
  ASSIGN(e->_right, right);
  
  return e;
}

+ (NSExpression *) expressionForSubquery: (NSExpression *)expression
                   usingIteratorVariable: (NSString *)variable
                               predicate: (id)predicate
{
  GSSubqueryExpression *e;

  e = AUTORELEASE([[GSSubqueryExpression alloc]
    initWithExpressionType: NSSubqueryExpressionType]);
  ASSIGN(e->_collection, expression);
  ASSIGN(e->_variable, variable);
  ASSIGN(e->_subpredicate, (NSPredicate *)predicate);

  return e;
}
// end 10.5 methods

// 10.6 methods...
+ (NSExpression *) expressionWithFormat: (NSString *)format, ...
{
  va_list ap;
  NSExpression *obj;

  if (NULL == format)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"[NSExpression+expressionWithFormat:]: NULL format"];
    }

  va_start(ap, format);
  obj = [self expressionWithFormat: format
			 arguments: ap];
  va_end(ap);

  return obj;
}

+ (NSExpression *) expressionWithFormat: (NSString *)format
			      arguments: (va_list)args
{
  /* The arguments are handed to the scanner and substituted where the
   * format references them, %@ becoming a constant expression and %K a
   * key path, as they are for a predicate format.  (Formatting them
   * into the string and parsing the result would lose what they were:
   * a string substituted for %@ would parse as a key path.)
   */
  NSMutableArray *arr = argumentsFromFormat(format, args);
  GSPredicateScanner *scanner = AUTORELEASE([[GSPredicateScanner alloc]
					      initWithString: format
							args: arr]);
  return [scanner parseExpression];
}

+ (NSExpression *) expressionWithFormat: (NSString *)format
			  argumentArray: (NSArray *)args
{
  GSPredicateScanner *scanner = AUTORELEASE([[GSPredicateScanner alloc]
					      initWithString: format
							args: args]);
  return [scanner parseExpression];
}
// End 10.6 methods

- (id) initWithExpressionType: (NSExpressionType)type
{
  if ((self = [super init]) != nil)
    {
      _type = type;
    }
  return self;
}

- (id) copyWithZone: (NSZone *)z
{
  return NSCopyObject(self, 0, z);
}

- (NSArray *) arguments
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (id) constantValue
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSString *) description
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSExpressionType) expressionType
{
  return _type;
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSString *) function
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSString *) keyPath
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSExpression *) operand
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSExpression *) requestExpression
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSExpression *) contextExpression
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (BOOL) isCountOnlyRequest
{
  [self subclassResponsibility: _cmd];
  return NO;
}

- (NSString *) variable
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSPredicate *) predicate
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSExpression *) leftExpression
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (NSExpression *) rightExpression
{
  [self subclassResponsibility: _cmd];
  return nil;
}

- (id) collection
{
  [self subclassResponsibility: _cmd];
  return nil;
}

/* Each kind of expression is archived as itself, under the name OS X gives
 * that kind, so the class is not collapsed to NSExpression here.
 */
- (void) encodeWithCoder: (NSCoder *)coder
{
  // FIXME
  [self subclassResponsibility: _cmd];
}

- (id) initWithCoder: (NSCoder *)coder
{
  // FIXME
  [self subclassResponsibility: _cmd];
  return nil;
}

+ (BOOL) supportsSecureCoding
{
  return YES;
}

- (id) awakeAfterUsingCoder: (NSCoder *)coder
{
  if ([coder requiresSecureCoding])
    {
      disableEvaluation(self);
    }
  return self;
}

- (void) allowEvaluation
{
  enableEvaluation(self);
}

- (void) dealloc
{
  enableEvaluation(self);
  [super dealloc];
}

- (id) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  [self subclassResponsibility: _cmd];
  return nil;
}

@end

@implementation GSConstantValueExpression

- (id) constantValue
{
  return _obj;
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      Class	c = object_getClass(_obj);

      [coder encodeInt: NSConstantValueExpressionType
		forKey: @"NSExpressionType"];
      /* The operand of a function expression is a constant standing for the
       * class the function belongs to, which is written by name.
       */
      if (_className != nil)
	{
	  [coder encodeObject: _className forKey: @"NSConstantValueClassName"];
	}
      else if (Nil != c && YES == class_isMetaClass(c))
	{
	  [coder encodeObject: NSStringFromClass((Class)_obj)
		       forKey: @"NSConstantValueClassName"];
	}
      else
	{
	  [coder encodeObject: _obj forKey: @"NSConstantValue"];
	}
    }
  else
    {
      [coder encodeObject: _obj];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  self = [super initWithExpressionType: NSConstantValueExpressionType];
  if (self == nil)
    {
      return nil;
    }

  if ([coder allowsKeyedCoding])
    {
      if ([coder containsValueForKey: @"NSConstantValueClassName"])
	{
	  NSString	*name;

	  name = decodeAllowing(coder, @"NSConstantValueClassName",
	    ALLOW([NSString class]));
	  ASSIGN(_className, name);
	  ASSIGN(_obj, (id)NSClassFromString(name));
	}
      else
	{
	  ASSIGN(_obj, decodeAllowing(coder, @"NSConstantValue",
	    ALLOW([NSString class], [NSNumber class], [NSDate class],
	      [NSData class], [NSArray class], [NSDictionary class],
	      [NSSet class], [NSOrderedSet class], [NSNull class],
	      [NSURL class], [NSUUID class])));
	}
    }
  else
    {
      ASSIGN(_obj, [coder decodeObject]);
    }

  return self;
}

- (BOOL) isEqual: (id)other
{
  GSConstantValueExpression	*o = other;

  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [GSConstantValueExpression class]])
    {
      return NO;
    }
  if (_obj == o->_obj)
    {
      return YES;
    }
  return [_obj isEqual: o->_obj];
}

- (NSUInteger) hash
{
  return [_obj hash];
}

- (NSString *) description
{
  if (nil == _obj || [_obj isKindOfClass: [NSNull class]])
    {
      return @"nil";
    }
  if ([_obj isKindOfClass: [NSString class]])
    {
      NSString		*string = (NSString *)_obj;
      NSUInteger	length = [string length];
      NSMutableString	*result;
      NSUInteger	i;

      /* Always a quoted literal: a bare word would read back as a key path.
       */
      result = [NSMutableString stringWithCapacity: length + 2];
      [result appendString: @"\""];
      for (i = 0; i < length; i++)
	{
	  unichar	c = [string characterAtIndex: i];

	  switch (c)
	    {
	      case '"':  [result appendString: @"\\\""]; break;
	      case '\\': [result appendString: @"\\\\"]; break;
	      case '\n': [result appendString: @"\\n"]; break;
	      case '\r': [result appendString: @"\\r"]; break;
	      case '\t': [result appendString: @"\\t"]; break;
	      default:   [result appendFormat: @"%C", c]; break;
	    }
	}
      [result appendString: @"\""];
      return result;
    }
  else if ([_obj isKindOfClass: [NSDate class]])
    {
      return [NSString stringWithFormat: @"CAST(%15.6f, \"NSDate\")",
                       [(NSDate*)_obj timeIntervalSinceReferenceDate]];
    }
  return [_obj description];
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  checkEvaluation(self, @"expression");
  if ([_obj isKindOfClass: [NSArray class]])
    {
      NSUInteger	count = [(NSArray*)_obj count];
      NSMutableArray	*tmp = [NSMutableArray arrayWithCapacity: count];
      NSUInteger	index = 0;

      while (index < count)
	{
	  id e = [(NSArray*)_obj objectAtIndex: index++];
	  id o;

	  /* Array index is not always a NSExpression object
	  * (e.g. When specified as an argument instead of
	  * an inline expression).
	  */
	  if ([e isKindOfClass: [NSExpression class]]) {
	    o = [e expressionValueWithObject: e context: context];
	  } else {
	    o = e;
	  }

	  [tmp addObject: o];
	}
      return tmp;
    }
  else
    {
      return _obj;
    }
}

- (void) dealloc
{
  RELEASE(_obj);
  RELEASE(_className);
  DEALLOC
}

- (id) copyWithZone: (NSZone*)zone
{
  GSConstantValueExpression *copy;

  copy = (GSConstantValueExpression *)[super copyWithZone: zone];
  /* OSX compatibility ... the content of a constant expression
   * is retained (because it may not support copying).
   */
  copy->_obj = RETAIN(_obj);
  copy->_className = [_className copyWithZone: zone];
  return copy;
}

- (id) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  return self;
}

@end

@implementation GSEvaluatedObjectExpression

- (NSString *) description
{
  return @"SELF";
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeInt: NSEvaluatedObjectExpressionType
		forKey: @"NSExpressionType"];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  DESTROY(self);

  return RETAIN([NSExpression expressionForEvaluatedObject]);
}

/* What is read is the shared expression, which evaluates to its argument. */
- (id) awakeAfterUsingCoder: (NSCoder *)coder
{
  return self;
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  return object;
}

- (id) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  return self;
}

- (NSString *) keyPath
{
  return @"SELF";
}
@end

@implementation GSVariableExpression

- (NSString *) description
{
  return [NSString stringWithFormat: @"$%@", _variable];
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeInt: NSVariableExpressionType forKey: @"NSExpressionType"];
      [coder encodeObject: _variable forKey: @"NSVariable"];
    }
  else
    {
      [coder encodeObject: _variable];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  self = [super initWithExpressionType: NSVariableExpressionType];
  if (self != nil)
    {
      if ([coder allowsKeyedCoding])
	{
	  ASSIGN(_variable, decodeAllowing(coder, @"NSVariable",
	    ALLOW([NSString class])));
	}
      else
	{
	  ASSIGN(_variable, [coder decodeObject]);
	}
    }

  return self;
}

- (BOOL) isEqual: (id)other
{
  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [GSVariableExpression class]])
    {
      return NO;
    }
  return [_variable isEqual: ((GSVariableExpression *)other)->_variable];
}

- (NSUInteger) hash
{
  return [_variable hash];
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  checkEvaluation(self, @"expression");
  return [context objectForKey: _variable];
}

- (NSString *) variable
{
  return _variable;
}

- (void) dealloc;
{
  RELEASE(_variable);
  DEALLOC
}

- (id) copyWithZone: (NSZone*)zone
{
  GSVariableExpression *copy;

  copy = (GSVariableExpression *)[super copyWithZone: zone];
  copy->_variable = [_variable copyWithZone: zone];
  return copy;
}

- (id) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  id result = [variables objectForKey: _variable];

  if (result != nil)
    {
      return [NSExpression expressionForConstantValue: result];
    }
  else
    {
      return self;
    }
}

@end

@implementation GSKeyPathExpression

- (NSString *) description
{
  return _keyPath;
}

/* OS X writes a key path as a function expression asking the object being
 * evaluated for the key, with the key path itself held by a specifier in the
 * arguments.
 */
- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      GSKeyPathSpecifierExpression	*specifier;
      NSString				*selector;

      selector = ([_keyPath rangeOfString: @"."].location == NSNotFound
	? @"valueForKey:" : @"valueForKeyPath:");

      specifier = [[GSKeyPathSpecifierExpression alloc]
	initWithExpressionType: NSKeyPathExpressionType];
      ASSIGN(specifier->_keyPath, _keyPath);

      [coder encodeInt: NSKeyPathExpressionType forKey: @"NSExpressionType"];
      [coder encodeObject: selector forKey: @"NSSelectorName"];
      [coder encodeObject: [NSExpression expressionForEvaluatedObject]
		   forKey: @"NSOperand"];
      [coder encodeObject: [NSArray arrayWithObject: specifier]
		   forKey: @"NSArguments"];
      RELEASE(specifier);
    }
  else
    {
      [coder encodeObject: _keyPath];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  self = [super initWithExpressionType: NSKeyPathExpressionType];
  if (self == nil)
    {
      return nil;
    }

  if ([coder allowsKeyedCoding])
    {
      NSArray	*arguments = decodeAllowing(coder, @"NSArguments",
	ALLOW([NSArray class], [NSExpression class]));
      id	first = ([arguments count] > 0
	? [arguments objectAtIndex: 0] : nil);
      NSExpression	*operand = decodeAllowing(coder, @"NSOperand",
	ALLOW([NSExpression class]));

      if ([first isKindOfClass: [GSKeyPathSpecifierExpression class]])
	{
	  ASSIGN(_keyPath, ((GSKeyPathSpecifierExpression *)first)->_keyPath);
	}
      else if ([coder containsValueForKey: @"NSKeyPath"])
	{
	  ASSIGN(_keyPath, decodeAllowing(coder, @"NSKeyPath",
	    ALLOW([NSString class])));
	}

      /* A key path reached through something else - $source.author, which
       * OS X writes as this kind with that something as its operand - is a
       * key path composition, and evaluating it against the operand is the
       * whole of what it means.  An operand standing for the object being
       * evaluated adds nothing, so it stays a plain key path.
       */
      if (nil != operand
	&& NO == [operand isKindOfClass: [GSEvaluatedObjectExpression class]])
	{
	  NSExpression	*path;

	  path = [NSExpression expressionForKeyPath: _keyPath];
	  DESTROY(self);
	  return RETAIN([NSExpression
	    expressionForKeyPathCompositionWithLeft: operand right: path]);
	}
    }
  else
    {
      ASSIGN(_keyPath, [coder decodeObject]);
    }

  return self;
}

- (BOOL) isEqual: (id)other
{
  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [GSKeyPathExpression class]])
    {
      return NO;
    }
  return [_keyPath isEqual: ((GSKeyPathExpression *)other)->_keyPath];
}

- (NSUInteger) hash
{
  return [_keyPath hash];
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  checkEvaluation(self, @"expression");
  return [object valueForKeyPath: _keyPath];
}

- (NSString *) keyPath
{
  return _keyPath;
}

- (void) dealloc;
{
  RELEASE(_keyPath);
  DEALLOC
}

- (id) copyWithZone: (NSZone*)zone
{
  GSKeyPathExpression *copy;

  copy = (GSKeyPathExpression *)[super copyWithZone: zone];
  copy->_keyPath = [_keyPath copyWithZone: zone];
  return copy;
}

- (id) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  return self;
}

@end

@implementation GSKeyPathSpecifierExpression

- (void) dealloc
{
  RELEASE(_keyPath);
  DEALLOC
}

- (NSString *) description
{
  return _keyPath;
}

- (NSString *) keyPath
{
  return _keyPath;
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      /* The kind OS X gives a specifier, which is not one of the kinds an
       * expression can be asked for.
       */
      [coder encodeInt: 10 forKey: @"NSExpressionType"];
      [coder encodeObject: _keyPath forKey: @"NSKeyPath"];
    }
  else
    {
      [coder encodeObject: _keyPath];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  self = [super initWithExpressionType: NSKeyPathExpressionType];
  if (self != nil)
    {
      if ([coder allowsKeyedCoding])
	{
	  ASSIGN(_keyPath, decodeAllowing(coder, @"NSKeyPath",
	    ALLOW([NSString class])));
	}
      else
	{
	  ASSIGN(_keyPath, [coder decodeObject]);
	}
    }

  return self;
}

@end

@implementation GSBinaryExpression

- (void) allowEvaluation
{
  [super allowEvaluation];
  [_left allowEvaluation];
  [_right allowEvaluation];
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeInt: [self expressionType] forKey: @"NSExpressionType"];
      [coder encodeObject: _left forKey: @"NSLeftExpression"];
      [coder encodeObject: _right forKey: @"NSRightExpression"];
    }
  else
    {
      int	type = (int)[self expressionType];

      [coder encodeValueOfObjCType: @encode(int) at: &type];
      [coder encodeObject: _left];
      [coder encodeObject: _right];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      self = [super initWithExpressionType:
	[coder decodeIntForKey: @"NSExpressionType"]];
      if (self != nil)
	{
	  ASSIGN(_left, decodeAllowing(coder, @"NSLeftExpression",
	    ALLOW([NSExpression class])));
	  ASSIGN(_right, decodeAllowing(coder, @"NSRightExpression",
	    ALLOW([NSExpression class])));
	}
    }
  else
    {
      int	type = 0;

      [coder decodeValueOfObjCType: @encode(int) at: &type];
      self = [super initWithExpressionType: (NSExpressionType)type];
      if (self != nil)
	{
	  ASSIGN(_left, [coder decodeObject]);
	  ASSIGN(_right, [coder decodeObject]);
	}
    }

  return self;
}

- (BOOL) isEqual: (id)other
{
  GSBinaryExpression	*o = other;

  if (self == other)
    {
      return YES;
    }
  if ([other class] != [self class])
    {
      return NO;
    }
  return [_left isEqual: o->_left] && [_right isEqual: o->_right];
}

- (NSUInteger) hash
{
  return [_left hash] ^ [_right hash];
}

- (id) copyWithZone: (NSZone*)zone
{
  GSBinaryExpression	*copy;

  copy = (GSBinaryExpression *)[super copyWithZone: zone];
  copy->_left = [_left copyWithZone: zone];
  copy->_right = [_right copyWithZone: zone];
  return copy;
}

- (void) dealloc
{
  RELEASE(_left);
  RELEASE(_right);
  DEALLOC
}

- (NSExpression *) leftExpression
{
  return _left;
}

- (NSExpression *) rightExpression
{
  return _right;
}

@end

@implementation GSKeyPathCompositionExpression

- (NSString *) description
{
  return [NSString stringWithFormat: @"%@.%@", _left, _right];
}

/* As OS X writes it: a key path expression whose operand is what the path
 * is reached through, the path itself an argument to valueForKeyPath:.
 * A right side that is not a plain key path has no such form, and keeps
 * the one this library has always written.
 */
- (void) encodeWithCoder: (NSCoder *)coder
{
  NSString	*path = [_right keyPath];

  if ([coder allowsKeyedCoding] && nil != path)
    {
      GSKeyPathSpecifierExpression	*specifier;

      specifier = [[GSKeyPathSpecifierExpression alloc]
	initWithExpressionType: NSKeyPathExpressionType];
      ASSIGN(specifier->_keyPath, path);

      [coder encodeInt: NSKeyPathExpressionType forKey: @"NSExpressionType"];
      [coder encodeObject: _left forKey: @"NSOperand"];
      [coder encodeObject: @"valueForKeyPath:" forKey: @"NSSelectorName"];
      [coder encodeObject: [NSArray arrayWithObject: specifier]
		   forKey: @"NSArguments"];
      RELEASE(specifier);
    }
  else
    {
      [super encodeWithCoder: coder];
    }
}

- (id) expressionValueWithObject: (id)object
                         context: (NSMutableDictionary *)context
{
  checkEvaluation(self, @"expression");
  object = [_left expressionValueWithObject: object context: context];
  return [_right expressionValueWithObject: object context: context];
}

- (NSString *) keyPath
{
  return nil;
}

- (id) _expressionWithSubstitutionVariables: (NSDictionary*)variables
{
  NSExpression	*left;
  NSExpression	*right;

  left = [_left _expressionWithSubstitutionVariables: variables];
  right = [_right _expressionWithSubstitutionVariables: variables];
  return [NSExpression expressionForKeyPathCompositionWithLeft: left
							 right: right];
}

@end

// Macro for checking set related expressions
#define CHECK_SETS \
do { \
  if ([rightValue isKindOfClass: [NSArray class]]) \
    { \
      rightSet = [NSSet setWithArray: rightValue]; \
    } \
  if (!rightSet) \
    { \
      [NSException raise: NSInvalidArgumentException \
	          format: @"Can't evaluate set expression; right subexpression is not a set (lhs = %@ rhs = %@)", leftValue, rightValue]; \
    } \
  if ([leftValue isKindOfClass: [NSArray class]]) \
    { \
      leftSet = [NSSet setWithArray: leftValue]; \
    } \
  if (!leftSet) \
    { \
      [NSException raise: NSInvalidArgumentException \
	          format: @"Can't evaluate set expression; left subexpression is not a set (lhs = %@ rhs = %@)", leftValue, rightValue]; \
    } \
 } while (0)

@implementation GSUnionSetExpression

- (NSString *) description
{
  return [NSString stringWithFormat: @"%@.%@", _left, _right];
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  id leftValue;
  id rightValue;
  NSSet *leftSet = nil;
  NSSet *rightSet = nil;
  NSMutableSet *result = nil;

  checkEvaluation(self, @"expression");
  leftValue = [_left expressionValueWithObject: object context: context];
  rightValue = [_right expressionValueWithObject: object context: context];
  CHECK_SETS;
    
  result = [NSMutableSet setWithSet: leftSet];
  [result unionSet: rightSet];

  return result;  
}

@end

@implementation GSIntersectSetExpression

- (NSString *) description
{
  return [NSString stringWithFormat: @"%@.%@", _left, _right];
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  id leftValue;
  id rightValue;
  NSSet *leftSet = nil;
  NSSet *rightSet = nil;
  NSMutableSet *result = nil;

  checkEvaluation(self, @"expression");
  leftValue = [_left expressionValueWithObject: object context: context];
  rightValue = [_right expressionValueWithObject: object context: context];
  CHECK_SETS;
  
  result = [NSMutableSet setWithSet: leftSet];
  [result intersectSet: rightSet];

  return result;
}

@end

@implementation GSMinusSetExpression

- (NSString *) description
{
  return [NSString stringWithFormat: @"%@.%@", _left, _right];
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  id leftValue;
  id rightValue;
  NSSet *leftSet = nil;
  NSSet *rightSet = nil;
  NSMutableSet *result = nil;

  checkEvaluation(self, @"expression");
  leftValue = [_left expressionValueWithObject: object context: context];
  rightValue = [_right expressionValueWithObject: object context: context];
  CHECK_SETS;
  
  result = [NSMutableSet setWithSet: leftSet];
  [result minusSet: rightSet];

  return result;
}

@end

@implementation GSSubqueryExpression

- (void) allowEvaluation
{
  [super allowEvaluation];
  [_collection allowEvaluation];
  [_subpredicate allowEvaluation];
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeInt: NSSubqueryExpressionType forKey: @"NSExpressionType"];
      [coder encodeObject: _collection forKey: @"NSCollection"];
      [coder encodeObject: _variable forKey: @"NSVariable"];
      [coder encodeObject: _subpredicate forKey: @"NSSubpredicate"];
    }
  else
    {
      [coder encodeObject: _collection];
      [coder encodeObject: _variable];
      [coder encodeObject: _subpredicate];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  self = [super initWithExpressionType: NSSubqueryExpressionType];
  if (self != nil)
    {
      if ([coder allowsKeyedCoding])
	{
	  ASSIGN(_collection, decodeAllowing(coder, @"NSCollection",
	    ALLOW([NSExpression class])));
	  ASSIGN(_variable, decodeAllowing(coder, @"NSVariable",
	    ALLOW([NSString class], [NSExpression class])));
	  ASSIGN(_subpredicate, decodeAllowing(coder, @"NSSubpredicate",
	    ALLOW([NSPredicate class])));
	}
      else
	{
	  ASSIGN(_collection, [coder decodeObject]);
	  ASSIGN(_variable, [coder decodeObject]);
	  ASSIGN(_subpredicate, [coder decodeObject]);
	}
    }

  return self;
}

- (BOOL) isEqual: (id)other
{
  GSSubqueryExpression	*o = (GSSubqueryExpression *)other;

  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [GSSubqueryExpression class]])
    {
      return NO;
    }
  return ([_collection isEqual: o->_collection]
    && [_variable isEqual: o->_variable]
    && [_subpredicate isEqual: o->_subpredicate]);
}

- (NSUInteger) hash
{
  return [_collection hash] ^ [_variable hash] ^ [_subpredicate hash];
}

- (id) copyWithZone: (NSZone*)zone
{
  GSSubqueryExpression	*copy;

  copy = (GSSubqueryExpression *)[super copyWithZone: zone];
  copy->_collection = [_collection copyWithZone: zone];
  copy->_variable = [_variable copyWithZone: zone];
  copy->_subpredicate = [_subpredicate copyWithZone: zone];
  return copy;
}

- (void) dealloc
{
  DESTROY(_collection);
  DESTROY(_variable);
  DESTROY(_subpredicate);
  DEALLOC
}

- (NSString *) description
{
  return [NSString stringWithFormat: @"SUBQUERY(%@, $%@, %@)",
    _collection, _variable, [_subpredicate predicateFormat]];
}

- (id) collection
{
  return _collection;
}

- (NSString *) variable
{
  return _variable;
}

- (NSPredicate *) predicate
{
  return _subpredicate;
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  id			collection;
  NSMutableArray	*result;

  checkEvaluation(self, @"expression");
  collection = [_collection expressionValueWithObject: object context: context];
  if (nil == collection)
    {
      return [NSArray array];
    }
  if (NO == [collection respondsToSelector: @selector(objectEnumerator)])
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"Subquery collection %@ is not a collection",
	NSStringFromClass([collection class])];
    }

  result = [NSMutableArray array];

  GS_FOR_IN(id, member, collection)
    {
      NSPredicate	*bound = _subpredicate;

      if (nil != _variable && nil != member)
	{
	  bound = [_subpredicate predicateWithSubstitutionVariables:
	    [NSDictionary dictionaryWithObject: member forKey: _variable]];
	}
      if ([bound evaluateWithObject: object])
	{
	  [result addObject: member];
	}
    }
  GS_END_FOR(collection);

  return result;
}

- (id) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  NSMutableDictionary	*outer;
  NSExpression		*collection;

  outer = AUTORELEASE([variables mutableCopy]);
  [outer removeObjectForKey: _variable];

  collection = [_collection _expressionWithSubstitutionVariables: variables];

  return [NSExpression expressionForSubquery: collection
		       usingIteratorVariable: _variable
				   predicate: [_subpredicate
		 predicateWithSubstitutionVariables: outer]];
}
@end

@implementation GSAggregateExpression

- (void) allowEvaluation
{
  [super allowEvaluation];
  [_collection makeObjectsPerformSelector: @selector(allowEvaluation)];
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeInt: NSAggregateExpressionType forKey: @"NSExpressionType"];
      [coder encodeObject: _collection forKey: @"NSCollection"];
    }
  else
    {
      [coder encodeObject: _collection];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  self = [super initWithExpressionType: NSAggregateExpressionType];
  if (self != nil)
    {
      if ([coder allowsKeyedCoding])
	{
	  ASSIGN(_collection, decodeAllowing(coder, @"NSCollection",
	    ALLOW([NSArray class], [NSExpression class])));
	}
      else
	{
	  ASSIGN(_collection, [coder decodeObject]);
	}
    }

  return self;
}

- (BOOL) isEqual: (id)other
{
  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [GSAggregateExpression class]])
    {
      return NO;
    }
  return [_collection isEqual: ((GSAggregateExpression *)other)->_collection];
}

- (NSUInteger) hash
{
  return [_collection hash];
}

- (id) copyWithZone: (NSZone*)zone
{
  GSAggregateExpression *copy;

  copy = (GSAggregateExpression *)[super copyWithZone: zone];
  copy->_collection = [_collection copyWithZone: zone];
  return copy;
}

- (void) dealloc
{
  DESTROY(_collection);
  DEALLOC
}

- (NSString *) description
{
  return [NSString stringWithFormat: @"%@", _collection];
}

- (id) collection
{
  return _collection;
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{ 
  NSMutableArray	*result = [NSMutableArray arrayWithCapacity:
						    [_collection count]];

  checkEvaluation(self, @"expression");
  GS_FOR_IN(NSExpression*, exp, _collection)
    {
      NSExpression *value;

      value = [exp expressionValueWithObject: object context: context];
      [result addObject: value];
    }
  GS_END_FOR(_collection);

  return result;
}
@end

@implementation GSFunctionExpression

- (void) allowEvaluation
{
  [super allowEvaluation];
  [_args makeObjectsPerformSelector: @selector(allowEvaluation)];
}

- (NSArray *) arguments
{
  return _args;
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      GSConstantValueExpression	*operand;
      NSString			*selector = _function;

      /* A function is named with its trailing colon in an archive. */
      if (NO == [selector hasSuffix: @":"])
	{
	  selector = [selector stringByAppendingString: @":"];
	}

      /* The operand stands for the class the function belongs to, which OS X
       * names _NSPredicateUtilities.  There is no such class here, so the
       * constant carries the name alone.
       */
      operand = [[GSConstantValueExpression alloc]
	initWithExpressionType: NSConstantValueExpressionType];
      ASSIGN(operand->_className, @"_NSPredicateUtilities");

      [coder encodeInt: NSFunctionExpressionType forKey: @"NSExpressionType"];
      [coder encodeObject: selector forKey: @"NSSelectorName"];
      [coder encodeObject: operand forKey: @"NSOperand"];
      [coder encodeObject: _args forKey: @"NSArguments"];
      RELEASE(operand);
    }
  else
    {
      [coder encodeObject: _function];
      [coder encodeObject: _args];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  NSString	*name;
  NSArray	*args;
  NSExpression	*operand = nil;

  if ([coder allowsKeyedCoding])
    {
      name = decodeAllowing(coder, @"NSSelectorName",
	ALLOW([NSString class]));
      args = decodeAllowing(coder, @"NSArguments",
	ALLOW([NSArray class], [NSExpression class]));
      operand = decodeAllowing(coder, @"NSOperand",
	ALLOW([NSExpression class]));
    }
  else
    {
      name = [coder decodeObject];
      args = [coder decodeObject];
    }

  DESTROY(self);

  /* An operand standing for a class is the placeholder a named function is
   * archived with; anything else is a receiver, and the archive is of the
   * form FUNCTION(receiver, "selector:", ...).
   */
  if ([operand isKindOfClass: [GSConstantValueExpression class]]
    && nil == ((GSConstantValueExpression *)operand)->_className)
    {
      return RETAIN([NSExpression expressionForFunction: operand
					   selectorName: name
					      arguments: args]);
    }
  else if (nil != operand
    && NO == [operand isKindOfClass: [GSConstantValueExpression class]])
    {
      return RETAIN([NSExpression expressionForFunction: operand
					   selectorName: name
					      arguments: args]);
    }

  return RETAIN([NSExpression expressionForFunction: name arguments: args]);
}

- (BOOL) isEqual: (id)other
{
  GSFunctionExpression	*o = other;

  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [GSFunctionExpression class]])
    {
      return NO;
    }
  if (NO == [_function isEqual: o->_function])
    {
      return NO;
    }
  if (_args == o->_args)
    {
      return YES;
    }
  return [_args isEqual: o->_args];
}

- (NSUInteger) hash
{
  return [_function hash] ^ [_args hash];
}

- (NSString *) description
{
  if (nil != _op && 1 == [_args count])
    {
      GSFunctionExpression      *a0 = [_args objectAtIndex: 0];

      if (YES == [a0 isKindOfClass: [self class]] && nil != a0->_op)
        {
          return [NSString stringWithFormat: @"%@(%@)", _op, a0];
        }
      return [NSString stringWithFormat: @"%@%@", _op, a0];
    }

  if (nil != _op)
    {
      GSFunctionExpression      *a0 = [_args objectAtIndex: 0];
      GSFunctionExpression      *a1 = [_args objectAtIndex: 1];

      if (YES == [a0 isKindOfClass: [self class]] && nil != a0->_op)
        {
          if (YES == [a1 isKindOfClass: [self class]] && nil != a1->_op)
            {
              return [NSString stringWithFormat: @"(%@) %@ (%@)", a0, _op, a1];
            }
          return [NSString stringWithFormat: @"(%@) %@ %@", a0, _op, a1];
        }

      if (YES == [a1 isKindOfClass: [self class]] && nil != a1->_op)
        {
          return [NSString stringWithFormat: @"%@ %@ (%@)", a0, _op, a1];
        }

      return [NSString stringWithFormat: @"%@ %@ %@", a0, _op, a1];
    }
  return [NSString stringWithFormat: @"%@(%@)", [self function], _args];
}

- (NSString *) function
{
  return _function;
}

- (NSString *) keyPath
{
  return nil;
}

- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{ 
  // temporary space 
  NSMutableArray	*eargs = [NSMutableArray arrayWithCapacity: _argc];
  unsigned int i;

  checkEvaluation(self, @"expression");
  for (i = 0; i < _argc; i++)
    {
      [eargs addObject: [[_args objectAtIndex: i] 
        expressionValueWithObject: object context: context]];
    }
  // apply method selector
  return [self performSelector: _selector
                    withObject: eargs];
}

- (void) dealloc;
{
  RELEASE(_args);
  RELEASE(_function);
  DEALLOC
}

- (id) copyWithZone: (NSZone*)zone
{
  GSFunctionExpression *copy;

  copy = (GSFunctionExpression *)[super copyWithZone: zone];
  copy->_function = [_function copyWithZone: zone];
  copy->_args = [_args copyWithZone: zone];
  return copy;
}

- (NSEnumerator*) _enum: (NSArray *)expressions
{
  id    o;

  /* Check to see if this is aggregating over a collection.
   */
  if (1 == _argc && [(o = [expressions lastObject])
    respondsToSelector: @selector(objectEnumerator)])
    {
      return [o objectEnumerator];
    }
  return [expressions objectEnumerator];
}

- (id) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  NSMutableArray *args = [NSMutableArray arrayWithCapacity: _argc];
  unsigned int i;
      
  for (i = 0; i < _argc; i++)
    {
      [args addObject: [[_args objectAtIndex: i] 
                           _expressionWithSubstitutionVariables: variables]];
    }

   return [NSExpression expressionForFunction: _function arguments: args];
}

- (id) _eval__chs: (NSArray *)expressions
{
  return [NSNumber numberWithInt: -[[expressions objectAtIndex: 0] intValue]];
}

- (id) _eval__first: (NSArray *)expressions
{
  return [[expressions objectAtIndex: 0] objectAtIndex: 0];
}

- (id) _eval__last: (NSArray *)expressions
{
  return [[expressions objectAtIndex: 0] lastObject];
}

- (id) _eval__index: (NSArray *)expressions
{
  id left = [expressions objectAtIndex: 0];
  id right = [expressions objectAtIndex: 1];

  if ([left isKindOfClass: [NSDictionary class]])
    {
      return [left objectForKey: right];
    }
  else
    {
      // raises exception if invalid
      return [left objectAtIndex: [right unsignedIntValue]];
    }
}

- (id) _eval__pow: (NSArray *)expressions
{
  id left = [expressions objectAtIndex: 0];
  id right = [expressions objectAtIndex: 1];

  return [NSNumber numberWithDouble:
    pow([left doubleValue], [right doubleValue])];
}

- (id) _eval__mul: (NSArray *)expressions
{
  id left = [expressions objectAtIndex: 0];
  id right = [expressions objectAtIndex: 1];

  return [NSNumber numberWithDouble: [left doubleValue] * [right doubleValue]];
}

- (id) _eval__div: (NSArray *)expressions
{
  id left = [expressions objectAtIndex: 0];
  id right = [expressions objectAtIndex: 1];

  return [NSNumber numberWithDouble: [left doubleValue] / [right doubleValue]];
}

- (id) _eval__add: (NSArray *)expressions
{
  id left = [expressions objectAtIndex: 0];
  id right = [expressions objectAtIndex: 1];

  return [NSNumber numberWithDouble: [left doubleValue] + [right doubleValue]];
}

- (id) _eval__sub: (NSArray *)expressions
{
  id left = [expressions objectAtIndex: 0];
  id right = [expressions objectAtIndex: 1];

  return [NSNumber numberWithDouble: [left doubleValue] - [right doubleValue]];
}

- (id) _eval__mod: (NSArray *)expressions
{
  id left = [expressions objectAtIndex: 0];
  id right = [expressions objectAtIndex: 1];

  return [NSNumber numberWithDouble:
    fmod([left doubleValue], [right doubleValue])];
}

- (id) _eval_count: (NSArray *)expressions
{
  NSAssert(_argc == 1, NSInternalInconsistencyException);
  return [NSNumber numberWithUnsignedInt:
    [[expressions objectAtIndex: 0] count]];
}

- (id) _eval_avg: (NSArray *)expressions 
{
  NSEnumerator  *e = [self _enum: expressions];
  double        sum = 0.0;
  unsigned      count = 0;
  id            o;
    
  while (nil != (o = [e nextObject]))
    {
      sum += [o doubleValue];
      count++;
    }
  if (count == 0)
    {
      return [NSNumber numberWithDouble: 0.0];
    }
  return [NSNumber numberWithDouble: sum / count];
}

- (id) _eval_max: (NSArray *)expressions
{
  NSEnumerator  *e = [self _enum: expressions];
  id            o = [e nextObject];
  double        max = (nil == o) ? 0.0 : [o doubleValue];
  double        cur;
  
  while (nil != (o = [e nextObject]))
    {
      cur = [o doubleValue];
      if (max < cur)
        {
          max = cur;
        }
    }
  return [NSNumber numberWithDouble: max];
}

- (id) _eval_min: (NSArray *)expressions
{
  NSEnumerator  *e = [self _enum: expressions];
  id            o = [e nextObject];
  double        min = (nil == o ? 0.0 : [o doubleValue]);
  double        cur;

  while (nil != (o = [e nextObject]))
    {
      cur = [o doubleValue];
      if (min > cur)
        {
          min = cur;
        }
    }
  return [NSNumber numberWithDouble: min];
}

- (id) _eval_sum: (NSArray *)expressions
{
  NSEnumerator  *e = [self _enum: expressions];
  double        sum = 0.0;
  id            o;

  while (nil != (o = [e nextObject]))
    {
      sum += [o doubleValue];
    }
  return [NSNumber numberWithDouble: sum];
}

- (id) _eval_CAST: (NSArray *)expressions
{
  id left = [expressions objectAtIndex: 0];
  id right = [expressions objectAtIndex: 1];

  if ([right isEqualToString: @"NSDate"])
    {
      return [NSDate dateWithTimeIntervalSinceReferenceDate:
	[left doubleValue]];
    }

  NSLog(@"Cast to unknown type %@", right);
  return nil;
}

- (id) _eval_uppercase: (NSArray *)expressions
{
  return [[expressions objectAtIndex: 0] uppercaseString];
}

- (id) _eval_lowercase: (NSArray *)expressions
{
  return [[expressions objectAtIndex: 0] lowercaseString];
}

- (id) _eval_now: (NSArray *)expressions
{
  return [NSDate date];
}

// add arithmetic functions: average, median, mode, stddev, sqrt, log, ln, exp, floor, ceiling, abs, trunc, random, randomn

@end



@implementation GSSelectorFunctionExpression

- (NSArray *) arguments
{
  return _args;
}

- (NSExpression *) operand
{
  return _target;
}

- (NSString *) function
{
  return _selectorName;
}

- (NSString *) keyPath
{
  return nil;
}

- (NSString *) description
{
  NSMutableString	*result;
  NSUInteger		i, count = [_args count];

  result = [NSMutableString stringWithFormat: @"FUNCTION(%@, \"%@\"",
    _target, _selectorName];
  if (count > 0)
    {
      [result appendString: @" "];	// OS X writes one here
    }
  for (i = 0; i < count; i++)
    {
      [result appendFormat: @", %@", [_args objectAtIndex: i]];
    }
  [result appendString: @")"];
  return result;
}

/* The receiver is sent the selector with the evaluated arguments, one per
 * colon in its name.  A result that is not an object is returned as an
 * NSNumber, as the rest of this file expects of a value.
 */
- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  id			target;
  SEL			selector;
  NSMethodSignature	*signature;
  NSInvocation		*invocation;
  NSUInteger		i, count = [_args count];
  const char		*type;

  target = [_target expressionValueWithObject: object context: context];
  if (nil == target)
    {
      return nil;
    }

  selector = NSSelectorFromString(_selectorName);
  signature = [target methodSignatureForSelector: selector];
  if (0 == selector || nil == signature)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"%@ does not respond to %@",
	NSStringFromClass([target class]), _selectorName];
    }
  if ([signature numberOfArguments] != count + 2)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"%@ takes %u arguments, %u given",
	_selectorName, (unsigned)([signature numberOfArguments] - 2),
	(unsigned)count];
    }

  invocation = [NSInvocation invocationWithMethodSignature: signature];
  [invocation setTarget: target];
  [invocation setSelector: selector];
  for (i = 0; i < count; i++)
    {
      id	value;

      value = [[_args objectAtIndex: i] expressionValueWithObject: object
							 context: context];
      [invocation setArgument: &value atIndex: i + 2];
    }
  [invocation invoke];

  type = [signature methodReturnType];
  if (0 == strcmp(type, @encode(void)))
    {
      return nil;
    }
  if (0 == strcmp(type, @encode(id)) || 0 == strcmp(type, @encode(Class)))
    {
      id	result = nil;

      [invocation getReturnValue: &result];
      return result;
    }

#define GSFETCH_NUMBER(ctype, method) \
  if (0 == strcmp(type, @encode(ctype))) \
    { \
      ctype	v = 0; \
      [invocation getReturnValue: &v]; \
      return [NSNumber method v]; \
    }

  GSFETCH_NUMBER(BOOL, numberWithBool:)
  GSFETCH_NUMBER(char, numberWithChar:)
  GSFETCH_NUMBER(int, numberWithInt:)
  GSFETCH_NUMBER(short, numberWithShort:)
  GSFETCH_NUMBER(long, numberWithLong:)
  GSFETCH_NUMBER(long long, numberWithLongLong:)
  GSFETCH_NUMBER(unsigned char, numberWithUnsignedChar:)
  GSFETCH_NUMBER(unsigned int, numberWithUnsignedInt:)
  GSFETCH_NUMBER(unsigned short, numberWithUnsignedShort:)
  GSFETCH_NUMBER(unsigned long, numberWithUnsignedLong:)
  GSFETCH_NUMBER(unsigned long long, numberWithUnsignedLongLong:)
  GSFETCH_NUMBER(float, numberWithFloat:)
  GSFETCH_NUMBER(double, numberWithDouble:)
#undef GSFETCH_NUMBER

  [NSException raise: NSInvalidArgumentException
	      format: @"%@ returns %s, which is not a value",
    _selectorName, type];
  return nil;
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeInt: NSFunctionExpressionType forKey: @"NSExpressionType"];
      [coder encodeObject: _selectorName forKey: @"NSSelectorName"];
      [coder encodeObject: _target forKey: @"NSOperand"];
      [coder encodeObject: _args forKey: @"NSArguments"];
    }
  else
    {
      [coder encodeObject: _selectorName];
      [coder encodeObject: _target];
      [coder encodeObject: _args];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  NSString	*name;
  NSExpression	*target;
  NSArray	*args;

  if ([coder allowsKeyedCoding])
    {
      name = decodeAllowing(coder, @"NSSelectorName",
	ALLOW([NSString class]));
      target = decodeAllowing(coder, @"NSOperand",
	ALLOW([NSExpression class]));
      args = decodeAllowing(coder, @"NSArguments",
	ALLOW([NSArray class], [NSExpression class]));
    }
  else
    {
      name = [coder decodeObject];
      target = [coder decodeObject];
      args = [coder decodeObject];
    }
  DESTROY(self);

  return RETAIN([NSExpression expressionForFunction: target
				       selectorName: name
					  arguments: args]);
}

- (id) copyWithZone: (NSZone *)zone
{
  return RETAIN(self);
}

- (NSExpression *) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  NSMutableArray	*args;
  NSUInteger		i, count = [_args count];

  args = [NSMutableArray arrayWithCapacity: count];
  for (i = 0; i < count; i++)
    {
      [args addObject: [[_args objectAtIndex: i]
	_expressionWithSubstitutionVariables: variables]];
    }
  return [NSExpression expressionForFunction:
    [_target _expressionWithSubstitutionVariables: variables]
				selectorName: _selectorName
				   arguments: args];
}

- (BOOL) isEqual: (id)other
{
  GSSelectorFunctionExpression	*o = other;

  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [GSSelectorFunctionExpression class]])
    {
      return NO;
    }
  return [_selectorName isEqual: o->_selectorName]
    && [_target isEqual: o->_target] && [_args isEqual: o->_args];
}

- (NSUInteger) hash
{
  return [_selectorName hash] ^ [_args hash];
}

- (void) dealloc
{
  RELEASE(_target);
  RELEASE(_selectorName);
  RELEASE(_args);
  [super dealloc];
}

@end

@implementation GSFetchExpression

- (NSExpression *) requestExpression
{
  return _request;
}

- (NSExpression *) contextExpression
{
  return _contextExpression;
}

- (BOOL) isCountOnlyRequest
{
  return _countOnly;
}

- (NSString *) keyPath
{
  return nil;
}

- (NSString *) description
{
  return [NSString stringWithFormat: @"FETCH(%@, %@, %@)",
    _request, _contextExpression, _countOnly ? @"YES" : @"NO"];
}

/* The request is run against the context, which is whatever object the
 * context expression evaluates to - this library knows nothing of Core
 * Data, so the two methods it needs are sent, not called.
 */
- (id) expressionValueWithObject: (id)object
			 context: (NSMutableDictionary *)context
{
  id			request;
  id			target;
  SEL			selector;
  NSMethodSignature	*signature;
  NSInvocation		*invocation;
  NSError		*error = nil;
  NSError		**errorPointer = &error;

  request = [_request expressionValueWithObject: object context: context];
  target = [_contextExpression expressionValueWithObject: object
						context: context];
  if (nil == request || nil == target)
    {
      return nil;
    }

  selector = _countOnly
    ? @selector(countForFetchRequest:error:)
    : @selector(executeFetchRequest:error:);
  signature = [target methodSignatureForSelector: selector];
  if (nil == signature)
    {
      [NSException raise: NSInvalidArgumentException
		  format: @"%@ cannot answer a fetch request",
	NSStringFromClass([target class])];
    }

  invocation = [NSInvocation invocationWithMethodSignature: signature];
  [invocation setTarget: target];
  [invocation setSelector: selector];
  [invocation setArgument: &request atIndex: 2];
  [invocation setArgument: &errorPointer atIndex: 3];
  [invocation invoke];

  if (_countOnly)
    {
      NSUInteger	count = 0;

      [invocation getReturnValue: &count];
      return [NSNumber numberWithUnsignedInteger: count];
    }
  else
    {
      id	result = nil;

      [invocation getReturnValue: &result];
      return result;
    }
}

- (void) encodeWithCoder: (NSCoder *)coder
{
  if ([coder allowsKeyedCoding])
    {
      [coder encodeInt: GSFetchRequestExpressionType
		forKey: @"NSExpressionType"];
      [coder encodeObject: _request forKey: @"NSFRExpression"];
      [coder encodeObject: _contextExpression forKey: @"NSMOCExpression"];
      [coder encodeBool: _countOnly forKey: @"NSCountOnlyFlag"];
    }
  else
    {
      [coder encodeObject: _request];
      [coder encodeObject: _contextExpression];
      [coder encodeValueOfObjCType: @encode(BOOL) at: &_countOnly];
    }
}

- (id) initWithCoder: (NSCoder *)coder
{
  self = [super initWithExpressionType: GSFetchRequestExpressionType];
  if (nil == self)
    {
      return nil;
    }
  if ([coder allowsKeyedCoding])
    {
      ASSIGN(_request, decodeAllowing(coder, @"NSFRExpression",
	ALLOW([NSExpression class])));
      ASSIGN(_contextExpression,
	decodeAllowing(coder, @"NSMOCExpression",
	ALLOW([NSExpression class])));
      _countOnly = [coder decodeBoolForKey: @"NSCountOnlyFlag"];
    }
  else
    {
      ASSIGN(_request, [coder decodeObject]);
      ASSIGN(_contextExpression, [coder decodeObject]);
      [coder decodeValueOfObjCType: @encode(BOOL) at: &_countOnly];
    }
  return self;
}

- (id) copyWithZone: (NSZone *)zone
{
  return RETAIN(self);
}

- (NSExpression *) _expressionWithSubstitutionVariables: (NSDictionary *)variables
{
  GSFetchExpression	*e;

  e = AUTORELEASE([[GSFetchExpression alloc]
    initWithExpressionType: GSFetchRequestExpressionType]);
  ASSIGN(e->_request,
    [_request _expressionWithSubstitutionVariables: variables]);
  ASSIGN(e->_contextExpression,
    [_contextExpression _expressionWithSubstitutionVariables: variables]);
  e->_countOnly = _countOnly;
  return e;
}

- (BOOL) isEqual: (id)other
{
  GSFetchExpression	*o = other;

  if (self == other)
    {
      return YES;
    }
  if (NO == [other isKindOfClass: [GSFetchExpression class]])
    {
      return NO;
    }
  return _countOnly == o->_countOnly && [_request isEqual: o->_request]
    && [_contextExpression isEqual: o->_contextExpression];
}

- (NSUInteger) hash
{
  return [_request hash] ^ [_contextExpression hash];
}

- (void) dealloc
{
  RELEASE(_request);
  RELEASE(_contextExpression);
  [super dealloc];
}

@end

@implementation NSArray (NSPredicate)

- (NSArray *) filteredArrayUsingPredicate: (NSPredicate *)predicate
{
  NSMutableArray	*result;
  NSEnumerator		*e = [self objectEnumerator];
  id			object;

  result = [NSMutableArray arrayWithCapacity: [self count]];
  while ((object = [e nextObject]) != nil)
    {
      if ([predicate evaluateWithObject: object] == YES)
        {
          [result addObject: object];  // passes filter
        }
    }
  return GS_IMMUTABLE(result);
}

@end

@implementation NSMutableArray (NSPredicate)

- (void) filterUsingPredicate: (NSPredicate *)predicate
{	
  unsigned	count = [self count];

  while (count-- > 0)
    {
      id	object = [self objectAtIndex: count];
	
      if ([predicate evaluateWithObject: object] == NO)
        {
          [self removeObjectAtIndex: count];
        }
    }
}

@end

@implementation NSSet (NSPredicate)

- (NSSet *) filteredSetUsingPredicate: (NSPredicate *)predicate
{
  NSMutableSet	*result;
  NSEnumerator	*e = [self objectEnumerator];
  id		object;

  result = [NSMutableSet setWithCapacity: [self count]];
  while ((object = [e nextObject]) != nil)
    {
      if ([predicate evaluateWithObject: object] == YES)
        {
          [result addObject: object];  // passes filter
        }
    }
  return GS_IMMUTABLE(result);
}

@end

@implementation NSMutableSet (NSPredicate)

- (void) filterUsingPredicate: (NSPredicate *)predicate
{
  NSMutableSet	*rejected;
  NSEnumerator	*e = [self objectEnumerator];
  id		object;

  rejected = [NSMutableSet setWithCapacity: [self count]];
  while ((object = [e nextObject]) != nil)
    {
      if ([predicate evaluateWithObject: object] == NO)
        {
          [rejected addObject: object];
        }
    }
  [self minusSet: rejected];
}

@end



@implementation GSPredicateScanner

- (id) initWithString: (NSString*)format
                 args: (NSArray*)args
{
  self = [super initWithString: format];
  if (self != nil)
    {
      _args = [args objectEnumerator];
    }
  return self;
}

- (id) nextArg
{
  return [_args nextObject];
}

- (BOOL) scanPredicateKeyword: (NSString *)key
{
  // save to back up
  unsigned loc = [self scanLocation];
  unichar c;
  
  [self setCaseSensitive: NO];
  if (![self scanString: key intoString: NULL])
    {
      // no match
      return NO;
    }

  if ([self isAtEnd])
    {
       // ok
      return YES;
    }
  
  // Does the next character still belong to the token?
  c = [[self string] characterAtIndex: [self scanLocation]];
  if (![[NSCharacterSet alphanumericCharacterSet] characterIsMember: c])
    {
      // ok
      return YES;
    }

  // back up
  [self setScanLocation: loc];
  // no match
  return NO;
}

- (NSPredicate *) parse
{
  NSPredicate *r = nil;

  NS_DURING
    {
      r = [self parsePredicate];
    }
  NS_HANDLER
    {
      NSLog(@"Parsing failed for %@ with %@", [self string], localException);
      [localException raise];
    }
  NS_ENDHANDLER

  if (![self isAtEnd])
    {
      [NSException raise: NSInvalidArgumentException 
		  format: @"Format string contains extra characters: \"%@\"", 
		   [self string]];
    }
  return r;
}

- (NSPredicate *) parsePredicate
{
  return [self parseAnd];
}

- (NSPredicate *) parseAnd
{
  NSPredicate	*l = [self parseOr];

  while ([self scanPredicateKeyword: @"AND"]
    || [self scanPredicateKeyword: @"&&"])
    {
      NSPredicate	*r = [self parseOr];

      if ([r isKindOfClass: [NSCompoundPredicate class]]
        && [(NSCompoundPredicate *)r compoundPredicateType]
        == NSAndPredicateType)
        {
          NSCompoundPredicate   *right = (NSCompoundPredicate*)r;

          // merge
          if ([l isKindOfClass: [NSCompoundPredicate class]]
            && [(NSCompoundPredicate *)l compoundPredicateType]
            == NSAndPredicateType)
            {
              NSCompoundPredicate       *left;
              NSMutableArray            *subs;

              left = (NSCompoundPredicate*)l;
              subs = [[left subpredicates] mutableCopy];
              [subs addObjectsFromArray: [right subpredicates]];
              l = [NSCompoundPredicate andPredicateWithSubpredicates: subs];
              [subs release];
            }
          else
            {
              NSMutableArray            *subs;

              subs = [[right subpredicates] mutableCopy];
              [subs insertObject: l atIndex: 0];
              l = [NSCompoundPredicate andPredicateWithSubpredicates: subs];
              [subs release];
            }
        }
      else if ([l isKindOfClass: [NSCompoundPredicate class]]
        && [(NSCompoundPredicate *)l compoundPredicateType]
        == NSAndPredicateType)
        {
          NSCompoundPredicate   *left;
          NSMutableArray        *subs;

          left = (NSCompoundPredicate*)l;
          subs = [[left subpredicates] mutableCopy];
          [subs addObject: r];
          l = [NSCompoundPredicate andPredicateWithSubpredicates: subs];
          [subs release];
        }
      else
        {
          l = [NSCompoundPredicate andPredicateWithSubpredicates: 
            [NSArray arrayWithObjects: l, r, nil]];
        }
    }
  return l;
}

- (NSPredicate *) parseNot
{
  if ([self scanString: @"(" intoString: NULL])
    {
      NSPredicate *r = [self parsePredicate];
	
      if (![self scanString: @")" intoString: NULL])
        {
          [NSException raise: NSInvalidArgumentException 
                      format: @"Missing ) in compound predicate"];
        }
      return r;
    }

  if ([self scanPredicateKeyword: @"NOT"] || [self scanPredicateKeyword: @"!"])
    {
      // -> NOT NOT x or NOT (y)
      return [NSCompoundPredicate
                 notPredicateWithSubpredicate: [self parseNot]];
    }

  if ([self scanPredicateKeyword: @"TRUEPREDICATE"])
    {
      return [NSPredicate predicateWithValue: YES];
    }
  if ([self scanPredicateKeyword: @"FALSEPREDICATE"])
    {
      return [NSPredicate predicateWithValue: NO];
    }
  
  return [self parseComparison];
}

- (NSPredicate *) parseOr
{
  NSPredicate	*l = [self parseNot];

  while ([self scanPredicateKeyword: @"OR"]
    || [self scanPredicateKeyword: @"||"])
    {
      NSPredicate	*r = [self parseNot];

      if ([r isKindOfClass: [NSCompoundPredicate class]]
        && [(NSCompoundPredicate *)r compoundPredicateType]
        == NSOrPredicateType)
        {
          NSCompoundPredicate   *right = (NSCompoundPredicate*)r;

          // merge
          if ([l isKindOfClass: [NSCompoundPredicate class]]
            && [(NSCompoundPredicate *)l compoundPredicateType]
            == NSOrPredicateType)
            {
              NSCompoundPredicate       *left = (NSCompoundPredicate*)l;
              NSMutableArray            *subs;

              subs = [[left subpredicates] mutableCopy];
              [subs addObjectsFromArray: [right subpredicates]];
              l = [NSCompoundPredicate orPredicateWithSubpredicates: subs];
              [subs release];
            }
          else
            {
              NSMutableArray            *subs;

              subs = [[right subpredicates] mutableCopy];
              [subs insertObject: l atIndex: 0];
              l = [NSCompoundPredicate orPredicateWithSubpredicates: subs];
              [subs release];
            }
        }
      else if ([l isKindOfClass: [NSCompoundPredicate class]]
        && [(NSCompoundPredicate *)l compoundPredicateType]
        == NSOrPredicateType)
        {
          NSCompoundPredicate   *left = (NSCompoundPredicate*)l;
          NSMutableArray        *subs;

          subs = [[left subpredicates] mutableCopy];
          [subs addObject: r];
          l = [NSCompoundPredicate orPredicateWithSubpredicates: subs];
          [subs release];
        }
      else
        {
          l = [NSCompoundPredicate orPredicateWithSubpredicates: 
            [NSArray arrayWithObjects: l, r, nil]];
        }
    }
  return l;
}

- (NSPredicate *) parseComparison
{ 
  // there must always be a comparison
  NSComparisonPredicateModifier modifier = NSDirectPredicateModifier;
  NSPredicateOperatorType type = 0;
  unsigned opts = 0;
  NSExpression *left;
  NSExpression *right;
  NSPredicate *p;
  BOOL negate = NO;

  if ([self scanPredicateKeyword: @"ANY"])
    {
      modifier = NSAnyPredicateModifier;
    }
  else if ([self scanPredicateKeyword: @"ALL"])
    {
      modifier = NSAllPredicateModifier;
    }
  else if ([self scanPredicateKeyword: @"NONE"])
    {
      modifier = NSAnyPredicateModifier;
      negate = YES;
    }
  else if ([self scanPredicateKeyword: @"SOME"])
    {
      modifier = NSAllPredicateModifier;
      negate = YES;
    }

  left = [self parseExpression];
  if ([self scanString: @"!=" intoString: NULL]
    || [self scanString: @"<>" intoString: NULL])
    {
      type = NSNotEqualToPredicateOperatorType;
    }
  else if ([self scanString: @"<=" intoString: NULL]
    || [self scanString: @"=<" intoString: NULL])
    {
      type = NSLessThanOrEqualToPredicateOperatorType;
    }
  else if ([self scanString: @">=" intoString: NULL]
    || [self scanString: @"=>" intoString: NULL])
    {
      type = NSGreaterThanOrEqualToPredicateOperatorType;
    }
  else if ([self scanString: @"<" intoString: NULL])
    {
      type = NSLessThanPredicateOperatorType;
    }
  else if ([self scanString: @">" intoString: NULL])
    {
      type = NSGreaterThanPredicateOperatorType;
    }
  else if ([self scanString: @"==" intoString: NULL]
    || [self scanString: @"=" intoString: NULL])
    {
      type = NSEqualToPredicateOperatorType;
    }
  else if ([self scanPredicateKeyword: @"MATCHES"])
    {
      type = NSMatchesPredicateOperatorType;
    }
  else if ([self scanPredicateKeyword: @"LIKE"])
    {
      type = NSLikePredicateOperatorType;
    }
  else if ([self scanPredicateKeyword: @"BEGINSWITH"])
    {
      type = NSBeginsWithPredicateOperatorType;
    }
  else if ([self scanPredicateKeyword: @"ENDSWITH"])
    {
      type = NSEndsWithPredicateOperatorType;
    }
  else if ([self scanPredicateKeyword: @"IN"])
    {
      type = NSInPredicateOperatorType;
    }
  else if ([self scanPredicateKeyword: @"CONTAINS"])
    {
      type = NSContainsPredicateOperatorType;
    }
  else if ([self scanPredicateKeyword: @"BETWEEN"])
    {
      // Requires special handling to transfer into AND of
      // two normal comparison predicates
      NSExpression *exp = [self parseSimpleExpression];
      NSArray *a = (NSArray *)[exp constantValue];
      NSNumber *lower, *upper;
      NSExpression *lexp, *uexp;
      NSPredicate *lp, *up;

      if (![a isKindOfClass: [NSArray class]])
        {
          [NSException raise: NSInvalidArgumentException
                       format: @"BETWEEN operator requires array argument"];
        }

      lower = [a objectAtIndex: 0];
      upper = [a objectAtIndex: 1];
      lexp = [NSExpression expressionForConstantValue: lower];
      uexp = [NSExpression expressionForConstantValue: upper];
      lp = [NSComparisonPredicate predicateWithLeftExpression: left 
                                  rightExpression: lexp
                                  modifier: modifier 
                                  type: NSGreaterThanOrEqualToPredicateOperatorType 
                                  options: opts];
      up = [NSComparisonPredicate predicateWithLeftExpression: left 
                                  rightExpression: uexp
                                  modifier: modifier 
                                  type: NSLessThanOrEqualToPredicateOperatorType 
                                  options: opts];
      return [NSCompoundPredicate andPredicateWithSubpredicates: 
                                       [NSArray arrayWithObjects: lp, up, nil]];
    }
  else
    {
      [NSException raise: NSInvalidArgumentException 
                   format: @"Invalid comparison predicate: %@", 
		   [[self string] substringFromIndex: [self scanLocation]]];
    }
 
  if ([self scanString: @"[cd]" intoString: NULL])
    {
      opts = NSCaseInsensitivePredicateOption
        | NSDiacriticInsensitivePredicateOption;
    }
  else if ([self scanString: @"[c]" intoString: NULL])
    {
      opts = NSCaseInsensitivePredicateOption;
    }
  else if ([self scanString: @"[d]" intoString: NULL])
    {
      opts = NSDiacriticInsensitivePredicateOption;
    }

  right = [self parseExpression];

  p = [NSComparisonPredicate predicateWithLeftExpression: left
                             rightExpression: right
                             modifier: modifier 
                             type: type 
                             options: opts];

  return negate ? [NSCompoundPredicate notPredicateWithSubpredicate: p] : p;
}

- (NSExpression *) parseExpression
{
  return [self parseBinaryExpression];
}

static NSString *
GSKeyPathIfKeyPath(NSExpression *expression)
{
  if (nil == expression
    || NSKeyPathExpressionType != [expression expressionType])
    {
      return nil;
    }
  return [expression keyPath];
}

- (NSExpression *) parseIdentifierExpression
{
  static NSCharacterSet *_identifier;
  NSString      *ident;

  // skip # as prefix if present (reserved words)
  (void)[self scanString: @"#" intoString: NULL];
  if (!_identifier)
    {
      ASSIGN(_identifier, [NSCharacterSet characterSetWithCharactersInString: 
	 @"_$abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"]);
    }

  if (![self scanCharactersFromSet: _identifier intoString: &ident])
    {
      [NSException raise: NSInvalidArgumentException 
                  format: @"Missing identifier: %@", 
                   [[self string] substringFromIndex: [self scanLocation]]];
    }

  return [NSExpression expressionForKeyPath: ident];
}

/* Up to n digits of the base given, as one character. */
static unichar
scanDigits(NSString *string, NSUInteger *location, unsigned n, unsigned base)
{
  NSUInteger	length = [string length];
  unichar	value = 0;

  while (n-- > 0 && *location < length)
    {
      unichar	c = [string characterAtIndex: *location];
      unsigned	digit;

      if (c >= '0' && c <= '9')
	digit = c - '0';
      else if (c >= 'a' && c <= 'f')
	digit = c - 'a' + 10;
      else if (c >= 'A' && c <= 'F')
	digit = c - 'A' + 10;
      else
	break;
      if (digit >= base)
	break;
      value = value * base + digit;
      (*location)++;
    }
  return value;
}

- (NSString *) parseQuotedLiteral: (unichar)quote
{
  NSString		*string = [self string];
  NSUInteger		length = [string length];
  NSUInteger		start = [self scanLocation];
  NSUInteger		location = start;
  NSMutableString	*result = [NSMutableString string];

  while (location < length)
    {
      unichar	c = [string characterAtIndex: location++];

      if (c == quote)
	{
	  [self setScanLocation: location];
	  return result;
	}
      if (c == '\\' && location < length)
	{
	  c = [string characterAtIndex: location++];
	  switch (c)
	    {
	      case 'n': c = '\n'; break;
	      case 't': c = '\t'; break;
	      case 'r': c = '\r'; break;
	      case 'u':
	      case 'U': c = scanDigits(string, &location, 4, 16); break;
	      case 'x': c = scanDigits(string, &location, 2, 16); break;
	      default:
		if (c >= '0' && c <= '7')
		  {
		    location--;
		    c = scanDigits(string, &location, 3, 8);
		  }
		break;
	    }
	}
      [result appendString: [NSString stringWithCharacters: &c length: 1]];
    }
  [NSException raise: NSInvalidArgumentException
	      format: @"Unterminated %s quoted literal at %lu",
    quote == '"' ? "double" : "single", (unsigned long)start];
  return nil;
}

- (NSExpression *) parseSimpleExpression
{
  unsigned      location;
  double        dbl;

  if ([self scanDouble: &dbl])
    {
      return [NSExpression expressionForConstantValue: 
                               [NSNumber numberWithDouble: dbl]];
    }

  // FIXME: handle integer, hex constants, 0x 0o 0b
  if ([self scanString: @"-" intoString: NULL])
    {
      return [NSExpression expressionForFunction: @"_chs" 
        arguments: [NSArray arrayWithObject: [self parseExpression]]];
    }

  if ([self scanString: @"(" intoString: NULL])
    {
      NSExpression *arg = [self parseExpression];
      
      if (![self scanString: @")" intoString: NULL])
        {
          [NSException raise: NSInvalidArgumentException 
                       format: @"Missing ) in expression"];
        }
      return arg;
    }

  if ([self scanString: @"{" intoString: NULL])
    {
      NSMutableArray *a = [NSMutableArray arrayWithCapacity: 10];

      if ([self scanString: @"}" intoString: NULL])
        {
          // empty
          return [NSExpression expressionForConstantValue: a];
        }
      // first element
      [a addObject: [self parseExpression]];
      while ([self scanString: @"," intoString: NULL])
        {
          // more elements
          [a addObject: [self parseExpression]];
        }

      if (![self scanString: @"}" intoString: NULL])
        {
          [NSException raise: NSInvalidArgumentException 
                      format: @"Missing } in aggregate"];
        }
      return [NSExpression expressionForConstantValue: a];
    }

  if ([self scanPredicateKeyword: @"NULL"]
    || [self scanPredicateKeyword: @"NIL"])
    {
      return [NSExpression expressionForConstantValue: [NSNull null]];
    }
  if ([self scanPredicateKeyword: @"TRUE"]
    || [self scanPredicateKeyword: @"YES"])
    {
      return [NSExpression expressionForConstantValue: 
        [NSNumber numberWithBool: YES]];
    }
  if ([self scanPredicateKeyword: @"FALSE"]
    || [self scanPredicateKeyword: @"NO"])
    {
      return [NSExpression expressionForConstantValue: 
        [NSNumber numberWithBool: NO]];
    }
  if ([self scanPredicateKeyword: @"SELF"])
    {
      return [NSExpression expressionForEvaluatedObject];
    }
  if ([self scanPredicateKeyword: @"SUBQUERY"])
    {
      NSExpression	*collection;
      NSExpression	*iterator;
      NSPredicate	*subpredicate;

      if (![self scanString: @"(" intoString: NULL])
        {
          [NSException raise: NSInvalidArgumentException
                      format: @"Missing ( in SUBQUERY"];
        }
      collection = [self parseExpression];
      if (![self scanString: @"," intoString: NULL])
        {
          [NSException raise: NSInvalidArgumentException
                      format: @"Missing , after SUBQUERY collection"];
        }
      if (![self scanString: @"$" intoString: NULL])
        {
          [NSException raise: NSInvalidArgumentException
                      format: @"Missing iterator variable in SUBQUERY"];
        }
      iterator = [self parseIdentifierExpression];
      if (![iterator keyPath])
        {
          [NSException raise: NSInvalidArgumentException
                      format: @"Invalid iterator variable in SUBQUERY: %@",
            iterator];
        }
      if (![self scanString: @"," intoString: NULL])
        {
          [NSException raise: NSInvalidArgumentException
                      format: @"Missing , after SUBQUERY iterator variable"];
        }
      subpredicate = [self parsePredicate];
      if (![self scanString: @")" intoString: NULL])
        {
          [NSException raise: NSInvalidArgumentException
                      format: @"Missing ) in SUBQUERY"];
        }

      return [NSExpression expressionForSubquery: collection
                           usingIteratorVariable: [iterator keyPath]
                                       predicate: subpredicate];
    }
  if ([self scanString: @"$" intoString: NULL])
    {
      // variable
      NSExpression *var = [self parseIdentifierExpression];

      if (![var keyPath])
        {
          [NSException raise: NSInvalidArgumentException 
                      format: @"Invalid variable identifier: %@", var];
        }
      return [NSExpression expressionForVariable: [var keyPath]];
    }
	
  location = [self scanLocation];

  if ([self scanString: @"%" intoString: NULL])
    {
      if ([self isAtEnd] == NO)
        {
          unichar   c = [[self string] characterAtIndex: [self scanLocation]];

          switch (c)
            {
              case '%':                         // '%%' is treated as '%'
                location = [self scanLocation];
                break;

              case 'K':
                [self setScanLocation: [self scanLocation] + 1];
                return [NSExpression expressionForKeyPath:
                  [self nextArg]];

              case '@':
                {
                  id    arg;

                  [self setScanLocation: [self scanLocation] + 1];
                  arg = [self nextArg];
                  if ([arg isKindOfClass: [NSExpression class]])
                    {
                      return arg;
                    }
                  return [NSExpression expressionForConstantValue: arg];
                }

              case 'c':
              case 'C':
              case 'd':
              case 'D':
              case 'i':
              case 'o':
              case 'O':
              case 'u':
              case 'U':
              case 'x':
              case 'X':
              case 'e':
              case 'E':
              case 'f':
              case 'g':
              case 'G':
                [self setScanLocation: [self scanLocation] + 1];
                return [NSExpression expressionForConstantValue:
                  [self nextArg]];

              case 'h':
                (void)[self scanString: @"h" intoString: NULL];
                if ([self isAtEnd] == NO)
                  {
                    c = [[self string] characterAtIndex: [self scanLocation]];
                    if (c == 'i' || c == 'u')
                      {
                        [self setScanLocation: [self scanLocation] + 1];
                        return [NSExpression expressionForConstantValue:
                          [self nextArg]];
                      }
                  }
                break;

              case 'q':
                (void)[self scanString: @"q" intoString: NULL];
                if ([self isAtEnd] == NO)
                  {
                    c = [[self string] characterAtIndex: [self scanLocation]];
                    if (c == 'i' || c == 'u' || c == 'x' || c == 'X')
                      {
                        [self setScanLocation: [self scanLocation] + 1];
                        return [NSExpression expressionForConstantValue:
                          [self nextArg]];
                      }
                  }
                break;
            }
        }

      [self setScanLocation: location];
    }
	
  if ([self scanString: @"\"" intoString: NULL])
    {
      return [NSExpression expressionForConstantValue:
	[self parseQuotedLiteral: '"']];
    }
	
  if ([self scanString: @"'" intoString: NULL])
    {
      return [NSExpression expressionForConstantValue:
	[self parseQuotedLiteral: '\'']];
    }

  if ([self scanString: @"@" intoString: NULL])
    {
      NSExpression *e = [self parseIdentifierExpression];

      if (![e keyPath])
        {
          [NSException raise: NSInvalidArgumentException 
                      format: @"Invalid keypath identifier: %@", e];
        }

      // prefix with keypath
      return [NSExpression expressionForKeyPath: 
        [NSString stringWithFormat: @"@%@", [e keyPath]]];
    }

  return [self parseIdentifierExpression];
}

- (NSExpression *) parseFunctionalExpression
{
  NSExpression *left = [self parseSimpleExpression];
    
  while (YES)
    {
      BOOL colonCall = NO;

      if ([self scanString: @"(" intoString: NULL]
        || (colonCall = [self scanString: @":(" intoString: NULL]))
        {
          // function - this parser allows for (max)(a, b, c) to be properly
          // recognized and even (%K)(a, b, c) if %K evaluates to "max".
          // The name may take its trailing colon as OS X writes it, as in
          // uppercase:(name); the colon becomes part of the function name.
          NSMutableArray *args = [NSMutableArray arrayWithCapacity: 5];
          NSString *name = GSKeyPathIfKeyPath(left);

          if (!name)
            {
              [NSException raise: NSInvalidArgumentException
                          format: @"Invalid function identifier: %@", left];
            }
          if (colonCall)
            {
              name = [name stringByAppendingString: @":"];
            }

          if (![self scanString: @")" intoString: NULL])
            {
              // any arguments
              // first argument
              [args addObject: [self parseExpression]];
              while ([self scanString: @"," intoString: NULL])
                {
                  // more arguments
                  [args addObject: [self parseExpression]];
                }

              if (![self scanString: @")" intoString: NULL])
                {
                  [NSException raise: NSInvalidArgumentException
                              format: @"Missing ) in function arguments"];
                }
            }
          /* Two of them are not named functions at all but forms of
           * their own: a selector sent to a receiver, and a fetch request
           * run against a context.
           */
          if ([name isEqualToString: @"FUNCTION"]
            || [name isEqualToString: @"FUNCTION:"])
            {
              NSExpression	*selectorExpression;
              id		selectorName;

              if ([args count] < 2)
                {
                  [NSException raise: NSInvalidArgumentException
                              format: @"FUNCTION needs a receiver and a"
                    @" selector name"];
                }
              selectorExpression = [args objectAtIndex: 1];
              selectorName
                = ([selectorExpression expressionType]
                    == NSConstantValueExpressionType)
                  ? [selectorExpression constantValue]
                  : [selectorExpression keyPath];
              if (NO == [selectorName isKindOfClass: [NSString class]])
                {
                  [NSException raise: NSInvalidArgumentException
                              format: @"FUNCTION needs a selector name, had"
                    @" %@", selectorExpression];
                }
              left = [NSExpression
                expressionForFunction: [args objectAtIndex: 0]
                         selectorName: selectorName
                            arguments: [args subarrayWithRange:
                              NSMakeRange(2, [args count] - 2)]];
            }
          else if ([name isEqualToString: @"FETCH"]
            || [name isEqualToString: @"FETCH:"])
            {
              GSFetchExpression	*fetch;

              if ([args count] < 2)
                {
                  [NSException raise: NSInvalidArgumentException
                              format: @"FETCH needs a request and a context"];
                }
              fetch = AUTORELEASE([[GSFetchExpression alloc]
                initWithExpressionType: GSFetchRequestExpressionType]);
              ASSIGN(fetch->_request, [args objectAtIndex: 0]);
              ASSIGN(fetch->_contextExpression, [args objectAtIndex: 1]);
              if ([args count] > 2)
                {
                  NSExpression	*flag = [args objectAtIndex: 2];
                  NSString	*word = ([flag expressionType]
                    == NSKeyPathExpressionType) ? [flag keyPath] : nil;

                  if (nil != word)
                    {
                      fetch->_countOnly = ([word caseInsensitiveCompare: @"YES"]
                        == NSOrderedSame
                        || [word caseInsensitiveCompare: @"TRUE"]
                        == NSOrderedSame);
                    }
                  else
                    {
                      fetch->_countOnly
                        = [[flag expressionValueWithObject: nil context: nil]
                          boolValue];
                    }
                }
              left = fetch;
            }
          else
            {
              left = [NSExpression expressionForFunction: name
                                               arguments: args];
            }
        }
      else if ([self scanString: @"[" intoString: NULL])
        {
          // index expression
          if ([self scanPredicateKeyword: @"FIRST"])
            {
              left = [NSExpression expressionForFunction: @"_first" 
                arguments: [NSArray arrayWithObject: left]];
            }
          else if ([self scanPredicateKeyword: @"LAST"])
            {
              left = [NSExpression expressionForFunction: @"_last" 
                arguments: [NSArray arrayWithObject: left]];
            }
          else if ([self scanPredicateKeyword: @"SIZE"])
            {
              left = [NSExpression expressionForFunction: @"count" 
                arguments: [NSArray arrayWithObject: left]];
            }
          else
            {
              left = [NSExpression expressionForFunction: @"_index" 
                arguments: [NSArray arrayWithObjects: left,
                [self parseExpression], nil]];
            }
          if (![self scanString: @"]" intoString: NULL])
            {   
              [NSException raise: NSInvalidArgumentException 
                          format: @"Missing ] in index argument"];
            }
        }
      else if ([self scanString: @"." intoString: NULL])
        {
          // keypath - this parser allows for (a).(b.c)
          // to be properly recognized
          // and even %K.((%K)) if the first %K evaluates to "a" and the 
          // second %K to "b.c"
          NSExpression *right;
		
          right = [self parseExpression];

          if (evaluatedObjectExpression != left)
            {
	      // if both are simple key expressions (identifiers)
	      if (GSKeyPathIfKeyPath(left) && GSKeyPathIfKeyPath(right))
	        {
                  // concatenate
                  left = [NSExpression expressionForKeyPath:
		    [NSString stringWithFormat: @"%@.%@",
		      [left keyPath], [right keyPath]]];
		}
	      else
		{
		  left = [NSExpression
		    expressionForKeyPathCompositionWithLeft: left
		    right: right];
		}
            }
          else
            {
              NSString	*path = GSKeyPathIfKeyPath(right);

              left = (nil == path)
                ? right
                : [NSExpression expressionForKeyPath: path];
            }
        }
      else
        {
          // done with suffixes
          return left;
        }
    }
}

- (NSExpression *) parsePowerExpression
{
  NSExpression *left = [self parseFunctionalExpression];
  
  while (YES)
    {
      NSExpression *right;
	
      if ([self scanString: @"**" intoString: NULL])
        {
          right = [self parseFunctionalExpression];
          left = [NSExpression expressionForFunction: @"raise:toPower:" 
            arguments: [NSArray arrayWithObjects: left, right, nil]];
        }
      else
        {
          return left;
        }
    }
}

- (NSExpression *) parseMultiplicationExpression
{
  NSExpression *left = [self parsePowerExpression];
	
  while (YES)
    {
      NSExpression *right;
	
      if ([self scanString: @"*" intoString: NULL])
        {
          right = [self parsePowerExpression];
          left = [NSExpression expressionForFunction: @"multiply:by:" 
            arguments: [NSArray arrayWithObjects: left, right, nil]];
        }
      else if ([self scanString: @"/" intoString: NULL])
        {
          right = [self parsePowerExpression];
          left = [NSExpression expressionForFunction: @"divide:by:" 
            arguments: [NSArray arrayWithObjects: left, right, nil]];
        }
      else
        {
          return left;
        }
    }
}

- (NSExpression *) parseAdditionExpression
{
  NSExpression *left = [self parseMultiplicationExpression];
  
  while (YES)
    {
      NSExpression *right;
	
      if ([self scanString: @"+" intoString: NULL])
        {
          right = [self parseMultiplicationExpression];
          left = [NSExpression expressionForFunction: @"add:to:"
            arguments: [NSArray arrayWithObjects: left, right, nil]];
        }
      else if ([self scanString: @"-" intoString: NULL])
        {
          right = [self parseMultiplicationExpression];
          left = [NSExpression expressionForFunction: @"from:subtract:"
            arguments: [NSArray arrayWithObjects: left, right, nil]];
        }
      else
        {
          return left;
        }
    }
}

- (NSExpression *) parseBinaryExpression
{
  NSExpression *left = [self parseAdditionExpression];
  
  while (YES)
    {
      if ([self scanString: @":=" intoString: NULL])	// assignment
        {
          // check left to be a variable?
          [self parseAdditionExpression];
          // FIXME
        }
      else
        {
          return left;
        }
    }
}
@end


#if OS_API_VERSION(MAC_OS_X_VERSION_10_6, GS_API_LATEST)


@implementation GSBlockPredicate

- (instancetype) initWithBlock: (GSBlockPredicateBlock)block
{
  if (nil == (self = [super init]))
    {
      return nil;
    }
  _block = (GSBlockPredicateBlock)[(id)block copy];
  return self;
}

- (instancetype) predicateWithSubstitutionVariables: 
  (GS_GENERIC_CLASS(NSDictionary,NSString*,id)*)variables
{
  return AUTORELEASE([[GSBoundBlockPredicate alloc] initWithBlock: _block
							 bindings: variables]);
}

- (BOOL) evaluateWithObject: (id)object
      substitutionVariables: (GS_GENERIC_CLASS(NSDictionary,
                                               NSString*,id)*)variables
{
  return CALL_NON_NULL_BLOCK(_block, object, variables);
}

- (BOOL) evaluateWithObject: (id)object
{
  return [self evaluateWithObject: object
            substitutionVariables: nil];
}

- (id) copyWithZone: (NSZone *) z
{
  Class c;

  c = [self class];
  return [[c allocWithZone: z] initWithBlock: _block];
}

- (void) dealloc
{
  [(id)_block release];
  _block = NULL;
  DEALLOC
}

- (NSString*) predicateFormat
{
  return [NSString stringWithFormat: @"BLOCKPREDICATE(%p)", (void*)_block];
}
@end

@implementation GSBoundBlockPredicate

- (instancetype) initWithBlock: (GSBlockPredicateBlock)block
                      bindings: (GS_GENERIC_CLASS(NSDictionary,
                                                   NSString*,id)*)bindings
{
  if (nil == (self = [super initWithBlock: block]))
    {
      return nil;
    }
  ASSIGN(_bindings, bindings);
  return self;
}

- (BOOL) evaluateWithObject: (id)object
{
  return [self evaluateWithObject: object
            substitutionVariables: _bindings];
}

- (id) copyWithZone: (NSZone *) z
{
  Class c;

  c = [self class];
  return [[c allocWithZone: z] initWithBlock: _block bindings: _bindings];
}

- (void) dealloc
{
  DESTROY(_bindings);
  DEALLOC
}
@end

#endif
