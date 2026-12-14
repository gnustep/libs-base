#import <Foundation/Foundation.h>
#import "Testing.h"

/* A composed character sequence is a grapheme cluster: a regional indicator
 * flag, an emoji with a skin tone modifier and a zero width joiner sequence
 * are each one sequence, as is a base character with combining marks.
 */

static NSString *
stringWithUnichars(const unichar *chars, NSUInteger length)
{
  return [NSString stringWithCharacters: chars length: length];
}

static BOOL
rangeAt(NSString *s, NSUInteger index, NSUInteger location, NSUInteger length)
{
  NSRange	r = [s rangeOfComposedCharacterSequenceAtIndex: index];

  return NSEqualRanges(r, NSMakeRange(location, length));
}

int main()
{
  NSAutoreleasePool	*arp = [NSAutoreleasePool new];
  /* two German flags */
  unichar		flags[] = {
    0xD83C, 0xDDE9, 0xD83C, 0xDDEA, 0xD83C, 0xDDE9, 0xD83C, 0xDDEA };
  /* 'a', thumbs up with a medium skin tone modifier, 'b' */
  unichar		modifier[] = {
    'a', 0xD83D, 0xDC4D, 0xD83C, 0xDFFD, 'b' };
  /* man, ZWJ, woman, ZWJ, girl */
  unichar		family[] = {
    0xD83D, 0xDC68, 0x200D, 0xD83D, 0xDC69, 0x200D, 0xD83D, 0xDC67 };
  /* 'e' with a combining acute accent, 'x' */
  unichar		combining[] = { 'e', 0x0301, 'x' };
  NSString		*s;
  NSMutableString	*m;
  BOOL			preUnicode9;

  START_SET("NSString composed character sequences")

  s = stringWithUnichars(flags, 8);

  /* ICU before 58 implements the grapheme cluster rules of Unicode 6.3,
   * which join all regional indicators in a row and neither join emoji
   * modifiers nor zero width joiner sequences.
   */
  preUnicode9 = rangeAt(s, 0, 0, 8);
  testHopeful = preUnicode9;

  PASS(rangeAt(s, 0, 0, 4), "a flag starts a sequence of four units");
  PASS(rangeAt(s, 2, 0, 4),
    "the second regional indicator of a flag is in the flag's sequence");
  PASS(rangeAt(s, 5, 4, 4), "the second flag is its own sequence");
  PASS(NSEqualRanges([s rangeOfComposedCharacterSequencesForRange:
    NSMakeRange(2, 3)], NSMakeRange(0, 8)),
    "a range across two flags extends to both flags");

  m = [[s mutableCopy] autorelease];
  PASS(rangeAt(m, 6, 4, 4), "a mutable string groups flags the same way");

  s = stringWithUnichars(modifier, 6);
  PASS(rangeAt(s, 1, 1, 4), "an emoji includes its skin tone modifier");
  PASS(rangeAt(s, 3, 1, 4), "a skin tone modifier belongs to its emoji");
  PASS(rangeAt(s, 5, 5, 1), "the character after the emoji is separate");

  s = stringWithUnichars(family, 8);
  PASS(rangeAt(s, 0, 0, 8), "a zero width joiner sequence is one sequence");
  PASS(rangeAt(s, 6, 0, 8), "the last emoji of a joiner sequence is in it");

  testHopeful = NO;

  s = stringWithUnichars(combining, 3);
  PASS(rangeAt(s, 1, 0, 2), "a combining mark belongs to its base character");
  PASS(rangeAt(s, 2, 2, 1), "the character after a combining mark is separate");

  s = @"abc";
  PASS(rangeAt(s, 1, 1, 1), "a plain character is its own sequence");

  END_SET("NSString composed character sequences")

  [arp release];
  return 0;
}
