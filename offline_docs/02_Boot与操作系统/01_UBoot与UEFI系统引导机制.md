# U-Boot 与 UEFI 系统引导机制深度解析

本文档旨在为 Linux 内核及底层驱动开发者提供关于 U-Boot 与 UEFI 的系统引导机制的全面参考，以支持项目中 E2000 和 M300 平台的底层启动开发工作。

## 一、 U-Boot (Universal Boot Loader) 深度剖析

U-Boot 是嵌入式 Linux 系统中最常用的 Bootloader，主要负责硬件初始化、内核加载以及向内核传递启动参数。本项目中，裸内核启动采用 U-Boot，并在 M300 平台作为主要系统引导。

### 1. U-Boot 的启动流程 (SPL/TPL 与 U-Boot Proper)

现代 U-Boot 的启动流程通常分为多个阶段，以适应嵌入式平台有限的内部 SRAM 空间：

*   **ROM Code (Boot ROM)**：芯片上电后执行的固化代码。主要负责探测启动介质（如 SPI Flash、SD Card、eMMC 等），并将第一阶段引导代码加载到内部 SRAM。
*   **SPL (Secondary Program Loader)**：由 ROM Code 加载运行。由于内部 SRAM 通常很小（如 64KB~256KB），SPL 的主要任务是初始化关键时钟、基本外设，最重要的是**初始化主内存 (DDR)**。之后，它会将完整的 U-Boot 加载到 DDR 中并跳转执行。
*   **TPL (Tertiary Program Loader)**：在某些极度受限的平台上，SPL 可能仍然太大，会引入 TPL 阶段，进一步细化加载过程（ROM -> TPL -> SPL -> U-Boot Proper）。
*   **U-Boot Proper**：运行在主存 (DDR) 中的完整 U-Boot。它提供命令行界面，初始化丰富的设备驱动（网络、USB、SATA 等），并负责最终加载 Linux Kernel、DTB (Device Tree Blob) 以及可能的 Initrd/Initramfs，最后跳转到内核执行。

### 2. 内核加载与参数传递

U-Boot 通过指定的地址加载内核和设备树。常用命令包括 `bootm` (Boot uImage), `bootz` (Boot zImage), `booti` (Boot ARM64 Image)。

*   **FDT (Flattened Device Tree)**：U-Boot 在跳转到内核之前，会修改/修补设备树。例如，它会将实际检测到的内存大小、MAC 地址、启动参数 (bootargs) 注入到 DTB 中的 `chosen` 节点。
*   **寄存器状态约定**：在跳转到内核入口点时，架构有一套标准的寄存器约定。例如在 ARM64 中：
    *   `x0`：必须为设备树在物理内存中的基地址 (物理地址，64位)。
    *   `x1, x2, x3`：保留为 0。

### 3. 环境配置与 bootargs

U-Boot 的环境变量是系统配置的核心。对于内核开发者，最重要的是 `bootargs` 变量，它作为内核的命令行参数 (Command Line)。
常见参数包括：
*   `console=ttyS0,115200`：指定内核打印的控制台串口。
*   `root=/dev/mtdblock3 rootfstype=jffs2 rw`：指定根文件系统的位置和类型（如本项目中的 jffs2）。
*   `earlyprintk` 或 `earlycon`：开启早期控制台打印，用于调试内核早期崩溃。

## 二、 UEFI (Unified Extensible Firmware Interface) 机制

在 E2000 平台上，由于其更倾向于服务器/桌面级架构，可能会选用 UEFI 来引导麒麟 V10 操作系统。

### 1. UEFI 的核心概念

UEFI 取代了传统的 BIOS，提供了一套标准的接口标准。与 U-Boot 不同，UEFI 提供了一个更抽象、更标准化的服务环境：
*   **Boot Services (BS)**：仅在引导阶段可用。提供内存管理、事件处理、协议 (Protocol) 接口加载等。当 OS 调用 `ExitBootServices()` 后，这些服务将被释放。
*   **Runtime Services (RT)**：在引导阶段和操作系统运行时均可用。提供时间服务 (RTC)、非易失性变量 (NVRAM 变量) 访问、重置系统等功能。内核可以通过 efi_runtime_services 结构体调用它们。

### 2. Linux 与 UEFI 的交互 (EFI Boot Stub)

现代 Linux 内核内置了 `EFI Boot Stub`。这意味着内核镜像 (如 vmlinuz) 本身就可以伪装成一个合法的 EFI 应用程序 (PE/COFF 格式)。
当 UEFI Firmware 加载该内核时，流程如下：
1.  UEFI 像加载普通 EFI 应用一样加载内核。
2.  内核中的 EFI Boot Stub 获取控制权。
3.  Stub 利用 UEFI Boot Services 获取系统信息（内存映射、ACPI 表/设备树指针、命令行参数）。
4.  Stub 分配内存，解压真实内核。
5.  Stub 调用 `ExitBootServices()`，终止 UEFI 对硬件的管理。
6.  Stub 跳转到真正的内核入口点。

### 3. ACPI vs Device Tree

UEFI 平台通常与 **ACPI (Advanced Configuration and Power Interface)** 结合使用，而不是 Device Tree。
*   ACPI 是一套非常庞杂的规范，它将硬件描述和电源管理方法编译成 AML (ACPI Machine Language) 字节码，存放在系统的固件中。
*   内核在启动时解析 ACPI 表 (如 DSDT, SSDT)，并由内核中的 ACPI 解释器执行 AML，从而探测设备并管理电源状态。
*   在 ARM64 服务器生态中，UEFI + ACPI 是标准配置（SBBR 规范）。但在一些嵌入式平台上，也可以采用 UEFI + Device Tree 的混合模式。

## 三、 本项目开发与调试指南

1.  **内核卡死在 "Starting kernel..."**
    *   **现象**：U-Boot 打印完 "Starting kernel..." 后无任何输出。
    *   **排查思路**：
        1. 检查串口配置。确认 `bootargs` 中的 `console` 参数与实际使用的调试串口一致。
        2. 开启 `earlycon`。在内核配置中启用 `CONFIG_SERIAL_EARLYCON`，并在 bootargs 添加 `earlycon`，以便尽早捕获打印。
        3. 检查设备树地址。确保 `x0` 寄存器传递的 DTB 物理地址有效，且 DTB 内容未被内核加载过程覆盖。
        4. 时钟与电源域。检查 U-Boot 是否关闭了某些内核启动必需的时钟。

2.  **根文件系统挂载失败 (Kernel panic - not syncing: VFS: Unable to mount root fs)**
    *   **排查思路**：
        1. 确认内核是否编译了对应的文件系统驱动（本项目需确认 `CONFIG_JFFS2_FS`）。
        2. 确认 `root=` 参数指向正确的设备节点。
        3. 如果使用 MTD，确保 MTD 分区信息正确加载（通常在 DTB 中配置，或者在 cmdline 中通过 `mtdparts=` 指定）。
