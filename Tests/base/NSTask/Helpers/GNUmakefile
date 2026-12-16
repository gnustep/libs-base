
include $(GNUSTEP_MAKEFILES)/common.make

TOOL_NAME = NSZombie processgroup testcat testecho testsleep testpwd teststdio testenvvar testsimple

NEEDS_GUI = NO

NSZombie_OBJC_FILES = NSZombie.m

processgroup_OBJC_FILES = processgroup.m

testcat_C_FILES = testcat.c

testecho_OBJC_FILES = testecho.m

testsleep_OBJC_FILES = testsleep.m

testpwd_OBJC_FILES = testpwd.m

teststdio_OBJC_FILES = teststdio.m

testenvvar_OBJC_FILES = testenvvar.m

testsimple_OBJC_FILES = testsimple.m

# Windows: how a task was started (STARTUPINFO), as a console program and
# as a GUI program (guiShown.m).
ifneq ($(filter mingw% windows%,$(GNUSTEP_TARGET_OS)),)
TOOL_NAME += startupinfo startupinfogui
startupinfo_C_FILES = startupinfo.c
startupinfogui_C_FILES = startupinfo.c
ifeq ($(GNUSTEP_TARGET_OS), windows)
startupinfogui_LDFLAGS += -Wl,-subsystem:windows -Wl,-entry:mainCRTStartup
else
startupinfogui_LDFLAGS += -mwindows
endif
endif

-include GNUmakefile.preamble
include $(GNUSTEP_MAKEFILES)/tool.make
-include GNUmakefile.postamble

