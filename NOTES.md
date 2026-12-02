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

### 2.3 Test the Objective-C Runtime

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

### 2.4 Record the libobjc2 Revision

For reproducibility, record the repository revision used for the build:

```bash
git rev-parse HEAD
```

Recorded revision:

```text
f37759cb200b99926e8245c763dbc89c2bd18daa
```

## 3. Compile and Run libs-base


- Identify the project build entry point.
- Document any additional dependencies.
- Compile `libs-base`.
- Run a basic executable or smoke test.
- Record the command and relevant output.

## 4. Run libs-base Unit Tests

- Identify the existing unit-test framework.
- Run the unit tests.
- Save or export the test output.
- Understand the existing test structure.
- Add one new passing unit test.

## 5. Conclusion

- Push the new unit test.
- Share the results with Keysight.
