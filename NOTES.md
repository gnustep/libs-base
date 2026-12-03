# Keysight Assignment Notes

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
  docker rm -f keysight-linux
  ```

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

#### 2.2.1 Clone source code and install
Clone the `libobjc2` repository and enter it:

```bash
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
git rev-parse HEAD
```

Recorded revision:

```text
f37759cb200b99926e8245c763dbc89c2bd18daa
```

### 2.3 Install tools-make
Since the libobjc2 was built and installed successful, this step is to build, install and configure GNU tools-make

#### 2.3.1 Clone the repository 
```bash
cd /workspace

git clone https://github.com/gnustep/tools-make.git

cd tools-make
```

#### 2.3.2 Configure tools-make
./configure \
    --prefix=/usr/local \ # define install location
    --with-layout=fhs \ # use standard linux file layout
    --with-library-combo=ng-gnu-gnu \ # use modern GNUstep Runtime and GNUstep class library
    --with-runtime-abi=gnustep-2.0 \ # Use modern Ojective-C ABI
    --enable-objc-arc \ # activate automatic pointer counter
    CC=clang \
    CXX=clang++ \
    LDFLAGS="-L/usr/local/lib" # link to point to library

#### 2.3.3 Build, Install and Load GNUstep environment 
```bash
make -j$(nproc)
make install
source /usr/local/share/GNUstep/Makefiles/GNUstep.sh
```
#### 2.3.4 Verify


```Bash
gnustep-config --objc-flags
```
Check if output contains -fobjc-runtime=gnustep-2.0

Then I need to use tools-make compile a real project to make sure tools-make is installed and configed correctly.
```bash
cd /tmp
mkdir test-tools-make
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

## 3. Compile and Run libs-base unit tests

### 3.1 Initialize GNUstep
Come back to the lib-base folder
```bash
cd /workspace/libs-base
```

Initialize GNUstep environment
```bash
source $(gnustep-config --variable=GNUSTEP_MAKEFILES)/GNUstep.sh

ldconfig
```

Check if test tools avaliable. gnustep-tests is the test tools from tools-make
```bash
which gnustep-tests
```

Expected result:

```
/usr/local/bin/gnustep-tests
```

### 3.2 Check existing Unit Tests
All the fundation class tests are located in the \Tests\base folder. According to the GNUstep's Tests/GNUmakefile, run ```make``` to build, then run ```make check```to run the tests.

#### 3.2.1 Run unit test and save the test results
According to the requirement of this assignment, I also need to save the test result. Then I need to run the cli below to check the results in console and save the results in unit-test.log file.
```bash
mkdir test-logs

set -o pipefail

make check 2>&1 | tee "test-logs/unit-test-$(date +'%Y-%m-%d_%H-%M-%S').txt"
```
mkdir test-logs: create a test-log folder to save the test-log files.
set -o pipefail: aovid pipe covers the fail before
2>&1: means combine stderr to stdout
tee: show and save file

The unit test log result is saved as unit-test<date_time>.txt in folder test-logs. the reason that I used .txt file to save the logs rather than using .log is because .log file is ignored in the gitignore settings. 

### 3.2.2 Inspect the test results.
In the unit-test<date_time>.txt, it contains a report of 19 Failed tests and 6 Failed files. It saves the log details in /workspace/libs-base/Tests/tests.log.

### 3.2.3 Extra: Test result visualization
To visualize the result, I want to use the log file for the visualizatrion purpose. According to the suggestion of my AI, I decide to use JUnit XML + Test Report Viewer to visualize the test results.

The purpose is to create a tree structure as the test feature of visual studio code. The tester can find which part's which test fails。

I created a Python script to convert the tests.log file into a json file to be used by JUnit. The script is saved in the folder TestScripts.
To convert the log file, use the command below:

![JUnit test report](NoteResources/JUnit.png)

```bash
python3 scripts/log_to_junit.py \
    Tests/tests.log \
    test-results/$(date +'%Y-%m-%d_%H-%M-%S').xml

```
A JUnit xml file be generated in folder test-results. It can be visualized by VS Code junit-report-viewer Extension (github link https://github.com/theluckystrike/junit-report-viewer-vscode). However, this extension is not avaliable at this moment. I used the plan B, A python package ma,ed junit2html to convert the JUnit XML to an HTML file for visualization.

Create a new folder named test-reports to save the HTML file as visible test results.

Run the commands below to install this python tool. What need to be notice that I added extra gitignore settings to avoid venv being added

```bash
apt-get update
apt-get install -y python3-venv

python3 -m venv .venv

source .venv/bin/activate

pip install junit2html
```
Once the package is installed, run the commands below to convert the Junit xml file to html
```bash

junit2html test-results/<the junit xml file name>.xml \
    test-reports/report.html

```
The test results report is generated as report.html file. It can be opened by a browser as shown below. The right side with "[F]" are Failed tests. 


## 4 Adding new unit tests

I need to add new unit tests using the existing GNUstep testing framework. 

I would like to create a unit test related to binary data processing. For real project, we might need to process the binary data relevant to hardware communication and measurement software.
I added a new folder in Test folder called AdditionalTests in the folder Test/base/ to storage my tests.

### 4.1 Understand the current unit test structure

The GNUstep libs-base project uses its own testing framework. The existing unit tests are organized under Tests/base/, primarily grouped by the Foundation classes or functionalities they cover.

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
make -C Tests check testobj=AdditionalTest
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

### 4.2 Create new unit test
I create a new file called subdata_boundary.m for my own unit tests
The tests cover:

* Binary data integrity, including embedded null bytes. (Test 1)

* Full-range and zero-length extraction. (Test 2 & Test 3)

* Boundary conditions. (Test 4)

* Exception handling for invalid ranges. (Test 5 & Test 6)

* Data independence when the original mutable buffer is modified. (Test 7)

Then I add the TestInfo empty file

### 4.3 Run the tests
I only want to run the newly added tests
run:
```bash
make -C Tests check testobj=AdditionalTests 2>&1 | tee "test-logs/unit-test-$(date +'%Y-%m-%d_%H-%M-%S').txt"
```

The results shows 8 newly added test passed
```
--- Running tests in base/AdditionalTests ---

      8 Passed tests

```

The related output in terminal are saved in foldder test-logs(unit-test-2026-12-04_15-17-42.txt). There are 8 passes because at test 7, there are 2 assertions.
This is the content of test.log file 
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

### 4.4 Visualize and save the test results
As I did in the last chapter, I can convert the test.log file into JUnit.xml file for visualization.
run
```bash
python3 scripts/log_to_junit.py \
    Tests/tests.log \
    test-results/$(date +'%Y-%m-%d_%H-%M-%S').xml
```
To convert this newly created xml file to HTML file for visualization, run
```bash
junit2html test-results/<the junit xml file name>.xml \
    test-reports/report_additiona.html
```
The new HTML is generated in folder test-reports.

## 5. Conclusion

- Push the new unit test.
- Share the results with Keysight.
