/* Says how it was started: whether its parent set a show state in
   STARTUPINFO (STARTF_USESHOWWINDOW), and which (wShowWindow). Built twice
   on Windows, as a console program and as a GUI program. */
#include <windows.h>
#include <stdio.h>

int
main(void)
{
  STARTUPINFOW	si;

  GetStartupInfoW(&si);
  printf("%d %u\n", (si.dwFlags & STARTF_USESHOWWINDOW) ? 1 : 0,
    (unsigned)si.wShowWindow);
  fflush(stdout);
  return 0;
}
