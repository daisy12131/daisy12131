#!/bin/bash

# online_m300_test.sh
# 在线 M300 自动化测试脚本
# 运行环境：在线 M300 平台 (Linux)

echo "=================================================="
echo "       在线 M300 自动化功能与外设测试脚本"
echo "=================================================="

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

# 1. 检查 I2C (SD3078 RTC)
echo ">>> 1. 测试 I2C 总线 (RTC SD3078) ..."
if [ -d "/sys/bus/i2c/devices" ]; then
    i2c_devs=$(ls -1 /sys/bus/i2c/devices 2>/dev/null | wc -l)
    if [ "$i2c_devs" -gt 0 ]; then
        print_pass "I2C 总线测试 (检测到 $i2c_devs 个设备节点)"
    else
        print_error "I2C 总线测试" "期望在 /sys/bus/i2c/devices 下看到 SD3078(0x38)" "目录存在但无设备节点" "I2C4 总线未连通或 RTC 芯片未响应"
    fi
else
    print_error "I2C 总线测试" "期望 /sys/bus/i2c/devices 目录存在" "系统未加载 I2C 子系统" "内核缺失 I2C 驱动"
fi

# 2. 检查 SFC NOR Flash 及 MTD 分区
echo ">>> 2. 测试 SFC 存储接口与 MTD 分区 ..."
if grep -q "mtd" /proc/mtd 2>/dev/null; then
    mtd_count=$(cat /proc/mtd | grep mtd | wc -l)
    if [ "$mtd_count" -ge 5 ]; then
        print_pass "SFC 存储测试 (检测到 $mtd_count 个 MTD 分区，符合预期)"
    else
        print_error "SFC 存储测试" "期望看到至少 5 个 MTD 分区" "仅检测到 $mtd_count 个分区" "NOR Flash 设备树分区配置错误"
    fi
else
    print_error "SFC 存储测试" "期望 /proc/mtd 输出包含 mtd 分区信息" "未找到 /proc/mtd 文件或内容为空" "SFC 总线驱动未加载"
fi

# 3. 检查 UART 串口节点 (UART1 调试)
echo ">>> 3. 测试 UART 串口 (PC 调试) ..."
tty_nodes=$(ls -1 /dev/ttyS* /dev/ttyAMA* 2>/dev/null | wc -l)
if [ "$tty_nodes" -gt 0 ]; then
    print_pass "UART 串口测试 (检测到 $tty_nodes 个设备节点)"
else
    print_error "UART 串口测试" "期望存在用于 UART1 调试的设备节点" "只检测到 $tty_nodes 个节点" "串口控制器驱动未加载或设备树未配置"
fi

# 4. 检查网卡桥接配置 (br0)
echo ">>> 4. 测试网络桥接配置 (br0 IP: 192.168.76.52) ..."
if ip link show | grep -q br0; then
    ip_addr=$(ip addr show br0 | grep -oP '(?<=inet\s)\d+(\.\d+){3}')
    if [ "$ip_addr" == "192.168.76.52" ]; then
        print_pass "网络桥接测试 (检测到 br0 且 IP 配置正确: $ip_addr)"
    else
        print_error "网络桥接测试" "期望 br0 的 IP 为 192.168.76.52" "检测到的 IP 为 '$ip_addr' 或未配置" "启动脚本未能正确绑定 eth1 到 br0 并分配 IP"
    fi
else
    print_error "网络桥接测试" "期望存在 br0 虚拟网桥" "未发现 br0 节点" "网桥模块未加载，或网络初始化失败"
fi

echo "=================================================="
echo "               在线 M300 测试结束"
echo "=================================================="
