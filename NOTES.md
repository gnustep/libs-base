# Keysight Assignment — Build and Testing Notes

## Objective

This assignment is intended to evaluate my ability to work in an unfamiliar technical environment. The goals are to:

- Understand the project structure.
- Resolve dependency problems.
- Compile the project successfully.
- Write tests.
- Document the complete workflow.

## 1. Set Up a Linux Build Environment

Because the required build environment is Linux and my development machine is macOS, I considered using either a virtual machine or Docker. I chose Docker because it is faster to set up and requires fewer system resources.

### 1.1 Create the Docker Environment

1. Create a `Dockerfile` containing the required build tools.
2. Create a `.dockerignore` file to exclude files that should not be sent to the Docker build context.
3. Build the image:

   ```bash
   docker build -t keysight-gnustep:1.0 .
   ```

4. Verify that the image was created:

   ```bash
   docker images
   ```

5. Start the container and mount the project directory:

   ```bash
   docker run -it \
     --name keysight-linux \
     -v "$(dirname "$PWD"):/workspace" \
     -w /workspace/libs-base \
     keysight-gnustep:1.0
   ```

6. Verify the Linux environment and mounted directory:

   ```bash
   cat /etc/os-release
   ls -la /workspace
   ```

### 1.2 Environment Notes

- The Docker image is based on Ubuntu 24.04 LTS.
- The image provides the tools needed to initialize the Linux build environment.
- The container is the running Linux environment created from that image.
- Docker on macOS may require permission to access the project directory. If mounting the directory fails, either grant Docker Full Disk Access in macOS settings or move the project outside a protected directory. Moving the project is the safer option when possible.
- If the container name is already in use, inspect the existing container before removing it:

  ```bash
  docker ps -a --filter name=^/keysight-linux$
  # Remove only if the existing container is no longer needed.
  docker rm -f keysight-linux
  ```

### 1.3 Chapter Summary

- Docker was selected because it is lighter and faster to set up than a virtual machine.
- The project directory is mounted at `/workspace` inside the container.
- The image, container, and mounted workspace were verified before proceeding with the build.

## 2. Install and Verify Build Tools

Before compiling, verify the current user, compiler, build system, Git, and mounted workspace:

```bash
whoami
clang --version
cmake --version
git --version
ls -la /workspace
```

### 2.1 Configure Clang

Clang is installed by the `Dockerfile`. If it is missing, install it inside the container:

```bash
apt-get update
apt-get install -y clang
```

Set Clang as the compiler for the current shell:

```bash
export CC=clang
export CXX=clang++
export OBJC=clang
export OBJCXX=clang++
```

### 2.2 Build and Install libobjc2

#### 2.2.1 Clone, Build, and Install libobjc2
Clone the `libobjc2` repository and enter it:

```bash
cd /workspace
git clone https://github.com/gnustep/libobjc2.git
cd libobjc2
```

Configure the project with CMake:

```bash
cmake -S . -B build \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER=clang \
  -DCMAKE_CXX_COMPILER=clang++ \
  -DCMAKE_OBJC_COMPILER=clang \
  -DCMAKE_OBJCXX_COMPILER=clang++ \
  -DCMAKE_INSTALL_PREFIX=/usr/local \
  -DGNUSTEP_INSTALL_TYPE=NONE
```

Build and install it:

```bash
cmake --build build --parallel "$(nproc)"
cmake --install build
ldconfig
```

`nproc` returns the number of available processing units, allowing the build to run multiple compilation jobs in parallel.

Expected build output includes:

```text
[100%] Linking C shared library libobjc.so
[100%] Built target objc
```

Verify the installation:

```bash
ldconfig -p | grep libobjc
find /usr/local -name 'libobjc.so*'
find /usr/local -name 'runtime.h'
```

Verify that CMake selected Clang:

```bash
grep -E 'CMAKE_(C|CXX|OBJC|OBJCXX)_COMPILER:' \
  build/CMakeCache.txt
```

The compiler paths should point to `clang` or `clang++`.

#### 2.2.2 Test the Objective-C Runtime

Create a small runtime test in `/tmp`:

```bash
cd /tmp

cat > test_runtime.m <<'EOF'
#include <objc/runtime.h>
#include <stdio.h>

int main(void)
{
    Class cls = objc_allocateClassPair(Nil, "TestClass", 0);

    if (cls == Nil)
        return 1;

    objc_registerClassPair(cls);
    printf("Class name: %s\n", class_getName(cls));
    printf("libobjc2 runtime works!\n");
    return 0;
}
EOF
```

Compile and run the test:

```bash
clang test_runtime.m \
  -fobjc-runtime=gnustep-2.0 \
  -L/usr/local/lib \
  -lobjc \
  -o test_runtime

./test_runtime
```

Expected output includes:

```text
libobjc2 runtime works!
```

#### 2.2.3 Record the libobjc2 Revision

For reproducibility, record the repository revision used for the build:

```bash
git -C /workspace/libobjc2 rev-parse HEAD
```

Recorded revision:

```text
f37759cb200b99926e8245c763dbc89c2bd18daa
```

### 2.3 Install tools-make
After successfully building and installing `libobjc2`, the next step is to build, install, and configure GNUstep Make (`tools-make`). It provides reusable build rules and configuration for GNUstep projects.

#### 2.3.1 Clone the Repository
```bash
cd /workspace

git clone https://github.com/gnustep/tools-make.git

cd tools-make
```

#### 2.3.2 Configure tools-make
```bash
./configure \
    --prefix=/usr/local \
    --with-layout=fhs \
    --with-library-combo=ng-gnu-gnu \
    --with-runtime-abi=gnustep-2.0 \
    --enable-objc-arc \
    CC=clang \
    CXX=clang++ \
    LDFLAGS="-L/usr/local/lib"
```

The configuration selects Clang, the modern GNUstep runtime ABI, and the standard Linux filesystem layout. ARC stands for Automatic Reference Counting.

#### 2.3.3 Build, Install and Load GNUstep Environment
```bash
make -j$(nproc)
make install
source /usr/local/share/GNUstep/Makefiles/GNUstep.sh
```
#### 2.3.4 Verify


```bash
gnustep-config --objc-flags
```
Verify that the output contains `-fobjc-runtime=gnustep-2.0`.

To verify the installation and configuration, I created a minimal Objective-C project and compiled it using GNUstep Make.
```bash
cd /tmp
mkdir -p test-tools-make
cd test-tools-make

cat > main.m <<'EOF'
#include <stdio.h>
#include <objc/runtime.h>

int main(void)
{
    printf("GNUstep Make works!\n");
    printf("Runtime class count: %d\n",
           objc_getClassList(NULL, 0));

    return 0;
}
EOF

cat > GNUmakefile <<'EOF'
GNUSTEP_MAKEFILES := $(shell gnustep-config --variable=GNUSTEP_MAKEFILES)

include $(GNUSTEP_MAKEFILES)/common.make

OBJC_PROGRAM_NAME = test_make
test_make_OBJC_FILES = main.m

include $(GNUSTEP_MAKEFILES)/objc.make
EOF

```

Compile and run
```bash
make messages=yes
./obj/test_make
```

Expected result:
```
GNUstep Make works!
Runtime class count: 6
```

The exact class count may vary with the runtime configuration.

### 2.4 Chapter Summary

- `libobjc2` was compiled with Clang and installed under `/usr/local`.
- The Objective-C runtime was verified with a standalone program.
- GNUstep `tools-make` was built, installed, and verified with a sample project.
- It is important that `libs-base`, `tools-make`, and `libobjc2` use the same runtime and installation paths.

## 3. Compile libs-base and Run Existing Unit Tests

### 3.1 Initialize GNUstep
Return to the `libs-base` repository.
```bash
cd /workspace/libs-base
```

Initialize the GNUstep environment:
```bash
source "$(gnustep-config --variable=GNUSTEP_MAKEFILES)/GNUstep.sh"

ldconfig
```

Verify that `gnustep-tests`, the testing utility provided by GNUstep Make, is available:
```bash
which gnustep-tests
```

Expected result:

```
/usr/local/bin/gnustep-tests
```

### 3.2 Configure and Build libs-base

After successfully building and verifying `libobjc2` and GNUstep Make, the next step was to configure and compile the `libs-base` project.

The configuration process checks the availability of the required dependencies, compiler compatibility, Objective-C runtime, and supported system features.

```bash
cd /workspace/libs-base

./configure

make -j$(nproc)
```
The nproc command returns the number of logical processing units available to the current process. Using make -j$(nproc) enables parallel compilation based on the available CPU resources, reducing the overall build time.

Unlike `libobjc2`, which uses CMake, `libs-base` uses Autoconf and GNUstep Make as its build infrastructure.

The generated shared library can be verified using:

```bash
find Source/obj -name 'libgnustep-base.so*'

ldd Source/obj/libgnustep-base.so
```

The `ldd` command is used to inspect the shared-library dependencies and verify that the expected Objective-C runtime is being loaded.

The library can then be installed using:

```bash
make install

ldconfig
```

After compilation and installation, the existing unit tests can be executed using:

```bash
make check
```

This incremental approach allows build configuration, compilation, library installation, and test execution to be verified independently, making potential issues easier to identify and isolate.

### 3.3 Execute Existing Unit Tests

Foundation tests are primarily organized under `Tests/base/`. The `make check` target invokes the GNUstep testing framework.

#### 3.3.1 Run Unit Tests and Capture Results

The following commands execute the test suite, display the output, and save it to a timestamped text file.

```bash
mkdir -p test-logs
set -o pipefail
make check 2>&1 | tee "test-logs/unit-test-$(date +'%Y-%m-%d_%H-%M-%S').txt"
```

`pipefail` prevents a successful `tee` command from masking a test command failure. `2>&1` combines standard error and standard output, while `tee` displays and saves the output.

The console output is saved in `test-logs/`. The detailed assertion-level log is generated separately at `Tests/tests.log`. To preserve it before another test run overwrites it:

```bash
cp Tests/tests.log "test-logs/detailed-$(date +'%Y-%m-%d_%H-%M-%S').txt"
```

#### 3.3.2 Baseline Results

| Outcome | Count |
| --- | ---: |
| Passed tests | 14,322 |
| Failed tests | 19 |
| Dashed hopes | 49 |
| Skipped sets | 7 |
| Failed files | 6 |
| Failed sets | 1 |

The complete suite did not pass. These results establish a baseline for comparison with subsequent runs. The root causes remain unconfirmed; potential areas for investigation include runtime selection, dependency configuration, time-zone data, and platform-specific behavior.

#### 3.3.3 Test Result Visualization

To simplify failure analysis, I introduced a reporting workflow that converts the detailed GNUstep log into JUnit-compatible XML using `scripts/log_to_junit.py`. The structured report provides a more accessible view of individual test results without modifying the existing testing framework.

```bash
python3 scripts/log_to_junit.py \
    Tests/tests.log \
    test-results/$(date +'%Y-%m-%d_%H-%M-%S').xml

```
A JUnit XML file is generated in `test-results/`. It can be visualized by the VS Code JUnit Report Viewer extension (https://github.com/theluckystrike/junit-report-viewer-vscode). Since the extension is not currently available, python tool `junit2html` is used as an alternative to convert the JUnit XML file to HTML. 

Create directories for the generated reports:

```bash
mkdir -p test-results test-reports
```

Install the reporting tool in a Python virtual environment inside Linux. Exclude the virtual environment from Git. A macOS virtual environment should not be reused inside the Linux container.

```bash
apt-get update
apt-get install -y python3-venv

python3 -m venv .venv

source .venv/bin/activate

python -m pip install junit2html
```
Once the package is installed, convert the JUnit XML report to HTML:
```bash

junit2html test-results/<timestamp>.xml \
    test-reports/report.html

```
The test result is generated as `report.html` and can be opened in a browser. Entries marked with `[F]` represent failed tests.

![JUnit test report](NoteResources/JUnit.png)

### 3.4 Chapter Summary

- The complete `libs-base` test suite was built and executed.
- The detailed test log was converted into JUnit XML and HTML reports.
- The baseline contains failures and incomplete test executions that require further investigation.
- What I can do better: A useful follow-up is to inspect the failed test names and verify the loaded GNUstep libraries, Objective-C runtime, time-zone data, and build configuration.


## 4. Add New Unit Tests

I selected binary data processing because it is relevant to hardware communication and measurement software. The additional tests focus on `NSData` and its `subdataWithRange:` method, using the existing GNUstep testing framework.

### 4.1 Understand the Existing Unit Test Structure

#### 4.1.1 Test Organization

The GNUstep `libs-base` project uses its own testing framework.
The existing unit tests are organized under `Tests/base/`,
primarily grouped by the Foundation classes or functionalities
they cover.

```text
Tests/
├── GNUmakefile
├── base/
│   ├── NSArray/
│   ├── NSData/
│   ├── NSString/
│   ├── NSDictionary/
│   ├── NSCalendarDate/
│   └── ...
└── tests.log
```
#### 4.1.2 Testing Framework

The existing testing framework provides several macros
through `Testing.h`:

| Macro | Purpose |
| --- | --- |
| `START_SET` | Defines the beginning of a test group |
| `END_SET` | Defines the end of a test group |
| `PASS` | Evaluates a condition and records whether the test passes or fails |
| `PASS_EXCEPTION` | Verifies that an operation throws the expected exception |

This allows additional tests to be implemented consistently
with the existing test infrastructure without introducing
external testing dependencies.

#### 4.1.3 Test Execution

The complete test suite can be executed using:

```bash
make check
```

The GNUstep Make system invokes the `gnustep-tests` utility,
which handles test discovery, compilation, execution,
and result collection.

To execute only the newly added tests:

```bash
make -C Tests check testobj=AdditionalTests
```

This allows individual test groups to be executed during
development without running the entire regression test suite.

#### 4.1.4 Test Results

The testing framework generates a console summary and a
detailed log file located at `Tests/tests.log`.

The framework distinguishes between several types of
test outcomes:

| Test Outcome | Description |
| --- | --- |
| Passed test | The assertion succeeds |
| Failed test | The assertion fails |
| Dashed hope | An anticipated failure |
| Skipped set | A test group is skipped |
| Failed file | A test program terminates before completing its execution |
| Failed set | A test group fails to complete successfully |

### 4.2 Design and Implement Additional Unit Tests
I created a new file called `subdata_boundary.m` for the additional tests.
The tests cover:

* Binary data integrity, including embedded null bytes. (Test 1)

* Full-range and zero-length extraction. (Test 2 & Test 3)

* Boundary conditions. (Test 4)

* Exception handling for invalid ranges. (Test 5 & Test 6)

* Data independence when the original mutable buffer is modified. (Test 7)

The folder also contains an empty [TestInfo](Tests/base/AdditionalTests/TestInfo) file. This marker enables automatic test discovery. Without it, the framework reported that no tests were found, even though the command ended with `All OK!`. Adding the marker resolved the discovery issue.

### 4.3 Run the Tests
To run only the newly added tests:
```bash
make -s -C Tests check testobj=AdditionalTests 2>&1 | tee "test-logs/unit-test-$(date +'%Y-%m-%d_%H-%M-%S').txt"
```

The results show that all eight assertions passed across seven test scenarios.
```
--- Running tests in base/AdditionalTests ---

      8 Passed tests

```

The terminal output is saved in `test-logs/unit-test-2026-12-04_15-17-42.txt`. There are 8 passed assertions because Test 7 contains two assertions.
The detailed test log contains:
```

Building in base/AdditionalTests
gmake[1]: Entering directory '/workspace/libs-base/Tests/base/AdditionalTests'
Making all for test_tool subdata_boundary...
 Compiling file subdata_boundary.m ...
 Linking test_tool subdata_boundary ...
gmake[1]: Leaving directory '/workspace/libs-base/Tests/base/AdditionalTests'
Testing subdata_boundary.m...
Running base/AdditionalTests/subdata_boundary.m...
Start set:       subdata_boundary.m:16 ... Additional tests for subdata boundary conditions
Passed test:     (2026-12-04 15:17:43.352 UTC)   subdata_boundary.m:31 ... subdata preserves binary content including zero bytes
Passed test:     (2026-12-04 15:17:43.352 UTC)   subdata_boundary.m:38 ... subdata with the full range equals original data
Passed test:     (2026-12-04 15:17:43.352 UTC)   subdata_boundary.m:45 ... subdata with zero length returns empty data
Passed test:     (2026-12-04 15:17:43.352 UTC)   subdata_boundary.m:52 ... zero-length range at the end is valid
Passed test:     (2026-12-04 15:17:43.353 UTC)   subdata_boundary.m:59 ... range exceeding data length raises NSRangeException
Passed test:     (2026-12-04 15:17:43.353 UTC)   subdata_boundary.m:66 ... starting position beyond data raises NSRangeException
Passed test:     (2026-12-04 15:17:43.353 UTC)   subdata_boundary.m:86 ... source data is successfully modified
Passed test:     (2026-12-04 15:17:43.353 UTC)   subdata_boundary.m:90 ... subdata remains unchanged after source mutation
End set:         subdata_boundary.m:92 ... Additional tests for subdata boundary conditions

real	0m0.025s
user	0m0.010s
sys	0m0.013s
Completed file:  subdata_boundary.m
```

### 4.4 Visualize and Save the Test Results
As in the previous chapter, the test log can be converted into a JUnit XML file for visualization:
```bash
python3 scripts/log_to_junit.py \
    Tests/tests.log \
    test-results/$(date +'%Y-%m-%d_%H-%M-%S').xml
```
To convert the generated XML report into HTML, run:
```bash
junit2html test-results/<timestamp>.xml \
    test-reports/report_additional.html
```
The new HTML file is generated in `test-reports/`.

### 4.5 Chapter Summary

- A new `NSData` boundary test was added under `Tests/base/AdditionalTests/`.
- The test covers binary data containing null bytes, full and empty ranges, invalid ranges, and independence from a mutable source buffer.
- All eight assertions passed across seven test scenarios.
- This chapter provided practical experience with Objective-C message sending, pointers, manual memory management, Foundation data types, and GNUstep test macros.

## 5. Conclusion

Through this assignment, I established a Linux development environment, built the required GNUstep dependencies from source using Clang, and executed the existing `libs-base` unit tests.

Working with an unfamiliar technology stack required me to understand the relationships between the compiler, Objective-C runtime, build system, and Foundation library. I approached the build incrementally, verifying individual components before proceeding to the next stage. This helped me isolate issues and understand the underlying dependencies.

I extended the existing GNUstep testing framework with seven test scenarios focused on binary data integrity, boundary conditions, exception handling, and independence from mutable source data. All eight assertions passed successfully. I also introduced a reporting workflow based on JUnit XML and HTML to improve readability and traceability.

Overall, the assignment allowed me to apply my existing software engineering experience to an unfamiliar native development environment through systematic troubleshooting, incremental verification, and technical documentation.
