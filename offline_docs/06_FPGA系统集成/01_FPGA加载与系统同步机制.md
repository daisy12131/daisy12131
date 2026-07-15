# FPGA 动态加载与系统集成机制解析

在现代异构计算系统中，CPU + FPGA 的架构越来越普遍。本项目中，FPGA 作为核心的交换网络和业务处理单元，其生命周期管理（尤其是开机加载）完全由“资源 M300”在 Linux 系统下主导完成。本文档详细解析其底层实现原理。

## 一、 FPGA 加载硬件接口协议 (以 Xilinx/典型 SRAM 型 FPGA 为例)

FPGA 的配置信息是存储在易失性 SRAM 中的，掉电丢失，每次上电都需要重新加载 Bitstream (比特流文件)。本项目采用了主控 CPU (资源 M300) 通过 **SPI 模式 (通常对应 FPGA 的 Slave SPI 或 Slave Serial 模式)** 向 FPGA 下发数据的设计。

### 1. 核心控制引脚时序
资源 M300 的 GPIO 连接了 FPGA 的几个关键配置引脚。依据项目的《功能设计文档》时序图，完整的硬件握手流程如下：

1.  **复位阶段 (PROGRAM_B)**：
    *   **动作**：资源 M300 将与 FPGA `PROGRAM_B` (或称 nCONFIG) 相连的 GPIO (`PB00`) 拉低至少 2ms。
    *   **效果**：FPGA 内部状态机复位，清空内部配置 SRAM。
2.  **准备阶段 (INIT_B)**：
    *   **动作**：资源 M300 将 `PROGRAM_B` 引脚拉高（释放复位）。
    *   **效果**：FPGA 经过内部初始化后，会将 `INIT_B` (对应 M300 GPIO `PB01`) 引脚拉高，表示它已经准备好接收配置数据了。CPU 端必须轮询等待或通过中断响应 `INIT_B` 拉高。
3.  **数据传输阶段 (SPI)**：
    *   **动作**：CPU 通过 SPI 总线 (`SPI0 (PB) CE0_PB03`) 将 Bitstream 文件逐字节发送给 FPGA (MOSI/D0)。
    *   **时钟**：由 CPU (SPI Master) 提供 CCLK。
4.  **完成阶段 (DONE / CONFIG_OK)**：
    *   **动作**：Bitstream 传输结束后，如果校验无误（CRC 校验通过），FPGA 会释放 `DONE` 引脚 (通常上拉变高)。
    *   **效果**：项目中定义了专用的状态信号 `FPGA_CONFIG_OK` (M300 端 `PB23`) 输出给各个节点。CPU 检测到此信号拉高，标志加载成功。

## 二、 Linux 内核空间 FPGA 加载实现 (FPGA Manager 框架)

Linux 内核提供了一个专门的子系统来处理 FPGA 的加载与管理：**FPGA Manager (`drivers/fpga/`)**。建议开发团队基于此标准框架编写驱动，而非在用户空间用脚本乱敲 GPIO 和 SPI 节点。

### 1. FPGA Manager 组件
*   **Core (核心层)**：提供通用的状态机（State Machine）来管理 FPGA 的上电、复位、加载、运行等状态，并暴露 sysfs 接口给用户空间。
*   **Manager Driver (管理驱动)**：负责实现具体硬件的时序控制。针对本项目，需要实现 `fpga_manager_ops` 中的回调函数：
    *   `state()`：读取当前 FPGA 状态（如通过读取 `CONFIG_OK` 引脚）。
    *   `write_init()`：执行拉低 `PROGRAM_B` 2ms，等待 `INIT_B` 拉高的硬件复位流程。
    *   `write()` / `write_sg()`：利用 Linux SPI 核心层的 API，将传入的 bitstream buf 写入 SPI 总线。
    *   `write_complete()`：等待并验证 `CONFIG_OK` 信号。

### 2. 用户空间触发加载
如果内核驱动正确注册了 FPGA Manager 框架，并在设备树中配置了对应的节点（如指定了用作 `PROGRAM_B`, `INIT_B`, `DONE` 的 gpios 引用），用户空间的加载过程非常简单且安全：

1.  将比特流文件 (如 `system.bit` 或转换后的 `.bin` 格式) 放入文件系统的 `/lib/firmware/` 目录下。
2.  通过 sysfs 触发加载：
    ```bash
    echo "system.bit" > /sys/class/fpga_manager/fpga0/firmware
    ```
    内核会自动异步读取该文件，并安全地通过 SPI 总线下发给 FPGA。

## 三、 基于配置完成状态的多节点同步

本项目的一个难点在于：FPGA 加载由资源 M300 完成，但其他节点（在线 M300、业务 E2000）的网卡（无 PHY 直连模式）必须等待 FPGA 内部的以太网 MAC/Switch 逻辑就绪后，才能成功初始化 `insmod` 网卡驱动，否则网络不通甚至导致内核挂起。

### 1. M300 节点的轮询机制
资源 M300 和在线 M300 都能物理接收到 `FPGA_CONFIG_OK` 信号 (GPIO `PB23`)。
*   在用户空间的启动脚本 (`/etc/init.d/` 或 systemd service) 中，在挂载网卡驱动前，应加入等待逻辑：
    ```bash
    # 伪代码：轮询 GPIO 状态
    while [ $(cat /sys/class/gpio/gpio_pb23/value) -eq 0 ]; do
        sleep 1
    done
    echo "FPGA is ready. Loading GMAC driver..."
    insmod /lib/modules/$(uname -r)/kernel/drivers/net/ethernet/xxx_gmac.ko
    ```

### 2. E2000 节点的盲延时策略
根据《功能设计文档》的时序图描述，**业务 E2000 无法直接读取 `CONFIG_OK` 引脚**，且使用标准的麒麟 OS 内核，无法单独延后 `insmod` GMAC 驱动。
*   **解决方案**：在 U-Boot 阶段增加固定的 `bootdelay` 引导等待时间（如 15 秒）。
*   **机制**：由于 E2000 启动时卡在 U-Boot（等待 15s），而资源 M300 的 Linux 内核早已启动并在这 15s 内完成了 FPGA 的加载。等 15s 超时后，E2000 开始启动 Linux Kernel 并初始化内部网卡驱动时，对端的 FPGA 交换网络已经就绪，从而保证了链路协商成功。