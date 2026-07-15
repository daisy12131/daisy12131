#!/bin/bash

# e2000_test.sh
# 业务 E2000 自动化测试脚本
# 运行环境：业务 E2000 平台 (麒麟 V10)

echo "=================================================="
echo "      业务 E2000 自动化功能与外设测试脚本"
echo "=================================================="

# 辅助函数：格式化输出错误信息
print_error() {
    local test_name=$1
    local expect_msg=$2
    local actual_msg=$3
    local possible_issue=$4
    echo "[失败] ${test_name}"
    echo "  - 已有什么: ${actual_msg}"
    echo "  - 少了什么: ${expect_msg}"
    echo "  - 问题可能在哪里: ${possible_issue}"
    echo "--------------------------------------------------"
}

print_pass() {
    local test_name=$1
    echo "[通过] ${test_name}"
    echo "--------------------------------------------------"
}

# 1. 检查 SATA 硬盘节点 (SATA1)
echo ">>> 1. 测试 SATA 总线 (SATA1 HQSSD 64G) ..."
# 假设主硬盘挂载为 sda 或者 E2000的系统盘为主分区
if lsblk | grep -q "disk"; then
    sata_info=$(lsblk -d -o NAME,SIZE | grep "disk")
    print_pass "SATA总线测试 (已检测到块设备: ${sata_info})"
else
    print_error "SATA总线测试" "期望检测到至少一个 SATA 硬盘节点 (如 sda)" "未在 lsblk 输出中发现任何 disk 节点" "SATA1 接口未连接、HQSSD 64G 硬盘故障或供电异常"
fi

# 2. 检查 I2C RTC 设备 (SD3078 挂载在 I2C2/MIO9)
echo ">>> 2. 测试 I2C 总线 (RTC SD3078) ..."
if [ -d "/sys/class/rtc/rtc0" ] || [ -d "/sys/bus/i2c/devices" ]; then
    # 由于不确定具体的设备树命名，只做宽泛检查
    rtc_path=$(find /sys/class/rtc/ -name "rtc*" | head -n 1)
    if [ -n "$rtc_path" ]; then
        print_pass "I2C RTC 测试 (检测到 RTC 节点: $rtc_path)"
    else
        print_error "I2C RTC 测试" "期望在 /sys/class/rtc 下找到 rtc 节点，对应 SD3078" "sysfs 存在但未能找到 rtc 设备节点" "I2C2(MIO9) 总线故障或 SD3078 芯片未响应"
    fi
else
     print_error "I2C RTC 测试" "期望 /sys/class/rtc/ 或 /sys/bus/i2c/devices 路径存在" "系统未加载相关子系统" "内核缺失 I2C 或 RTC 驱动配置"
fi

# 3. 检查虚拟网卡 (tap_zx 等)
echo ">>> 3. 测试虚拟网卡与网络配置 ..."
tap_zx_exist=$(ip link show | grep tap_zx)
if [ -n "$tap_zx_exist" ]; then
    print_pass "虚拟网卡测试 (已检测到 tap_zx 节点)"
else
    print_error "虚拟网卡测试" "期望系统中存在 tap_zx 虚拟网卡隧道" "ip link 输出中未发现 tap_zx" "TUN/TAP 驱动未加载或网络初始化脚本未执行"
fi

# 4. 检查内部通信网络 Ping 测试 (资源 M300 192.168.76.53)
echo ">>> 4. 测试内部通信网络 (Ping 资源 M300) ..."
if ping -c 3 -W 2 192.168.76.53 > /dev/null 2>&1; then
    print_pass "内部通信网络测试 (Ping 192.168.76.53 成功)"
else
    print_error "内部通信网络测试" "期望能够 ping 通 192.168.76.53 (资源 M300)" "Ping 请求超时或目标不可达" "底层 GMAC0 连接异常、tap_zx 未配置正确 IP，或 FPGA 交换网络未就绪"
fi

# 5. 检查 UART 串口节点 (UART1 RS232 调试串口)
echo ">>> 5. 测试 UART 串口 (调试串口 UART1) ..."
tty_nodes=$(ls /dev/ttyS* /dev/ttyAMA* 2>/dev/null | wc -l)
if [ "$tty_nodes" -gt 0 ]; then
    print_pass "UART串口测试 (已检测到串口设备节点数量: $tty_nodes)"
else
    print_error "UART串口测试" "期望 /dev/ 下存在 ttyS* 或 ttyAMA* 节点" "未发现相应的字符设备节点" "串口控制器驱动未加载或设备树配置错误"
fi

echo "=================================================="
echo "               业务 E2000 测试结束"
echo "=================================================="
