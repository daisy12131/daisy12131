#!/bin/bash

# resource_m300_test.sh
# 资源 M300 自动化测试脚本
# 运行环境：资源 M300 平台 (Linux)

echo "=================================================="
echo "       资源 M300 自动化功能与外设测试脚本"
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

# 1. 检查 I2C (SD5075 温度传感器, SD3078 RTC)
echo ">>> 1. 测试 I2C 总线与传感器 (RTC & 温度传感器) ..."
if [ -d "/sys/bus/i2c/devices" ]; then
    # 由于设备树不同，粗略扫描所有 I2C 设备
    i2c_devs=$(ls -1 /sys/bus/i2c/devices 2>/dev/null | wc -l)
    if [ "$i2c_devs" -gt 0 ]; then
        print_pass "I2C 总线测试 (检测到 $i2c_devs 个设备节点)"
    else
        print_error "I2C 总线测试" "期望在 /sys/bus/i2c/devices 下看到 SD5075(0x49) 或 SD3078(0x38)" "发现目录存在但无设备挂载" "I2C3/I2C4 总线未连通或传感器硬件异常"
    fi
else
    print_error "I2C 总线测试" "期望 /sys/bus/i2c/devices 目录存在" "系统未加载 I2C 子系统驱动" "内核缺失 I2C 驱动配置"
fi

# 2. 检查 SFC NOR Flash 及 MTD 分区
echo ">>> 2. 测试 SFC 存储接口与 MTD 分区 ..."
if grep -q "mtd" /proc/mtd 2>/dev/null; then
    mtd_count=$(cat /proc/mtd | grep mtd | wc -l)
    if [ "$mtd_count" -ge 5 ]; then
        print_pass "SFC 存储测试 (检测到 $mtd_count 个 MTD 分区，符合预期)"
    else
        print_error "SFC 存储测试" "期望看到至少 5 个 MTD 分区 (uboot, uImage, dtb, rootfs, opt)" "仅检测到 $mtd_count 个分区" "NOR Flash (GD25S512MD) 设备树分区配置错误或硬件容量识别异常"
    fi
else
    print_error "SFC 存储测试" "期望 /proc/mtd 输出包含 mtd 分区信息" "未找到 /proc/mtd 文件或内容为空" "SFC 总线驱动未加载或 Flash 芯片未焊接/损坏"
fi

# 3. 检查 PWM 节点 (风扇控制)
echo ">>> 3. 测试 PWM 通道 (散热风扇控制) ..."
if [ -d "/sys/class/pwm" ] || [ -d "/sys/class/hwmon" ]; then
    # 检查是否有风扇设备
    pwm_found=$(find /sys/class/ -name "pwm*" 2>/dev/null | wc -l)
    if [ "$pwm_found" -gt 0 ] || ls -1 /sys/class/hwmon/hwmon* 1> /dev/null 2>&1; then
        print_pass "PWM 风扇控制测试 (检测到相关节点)"
    else
        print_error "PWM 风扇控制测试" "期望在 /sys/class/pwm 或 /sys/class/hwmon 下找到控制节点" "存在相关类目录，但无具体设备节点" "PWM0/PWM1 设备树未配置或驱动未挂载"
    fi
else
    print_error "PWM 风扇控制测试" "期望存在 /sys/class/pwm 或 /sys/class/hwmon 目录" "系统没有相关的硬件监控子系统" "内核缺少 hwmon/pwm 驱动模块"
fi

# 4. 检查 UART 串口节点 (UART1,4,5,6,7)
echo ">>> 4. 测试 UART 串口 (认证、控制、微电等) ..."
tty_nodes=$(ls -1 /dev/ttyS* /dev/ttyAMA* 2>/dev/null | wc -l)
if [ "$tty_nodes" -ge 4 ]; then
    print_pass "UART 串口测试 (检测到 $tty_nodes 个设备节点)"
else
    print_error "UART 串口测试" "期望存在至少 4 个以上的串口设备节点 (用于 UART1,4,5,6,7)" "只检测到 $tty_nodes 个节点" "外围串口引脚未在设备树中复用或使能"
fi

# 5. 检查虚拟网卡及 IP 配置 (tap_zy)
echo ">>> 5. 测试虚拟网卡 (tap_zy) ..."
if ip link show | grep -q tap_zy; then
    ip_addr=$(ip addr show tap_zy | grep -oP '(?<=inet\s)\d+(\.\d+){3}')
    if [ "$ip_addr" == "192.168.76.53" ]; then
        print_pass "虚拟网卡测试 (检测到 tap_zy 且 IP 配置正确: $ip_addr)"
    else
        print_error "虚拟网卡测试" "期望 tap_zy 的 IP 为 192.168.76.53" "检测到的 IP 为 '$ip_addr' 或未配置" "系统启动时网卡 IP 绑定脚本未正确执行"
    fi
else
    print_error "虚拟网卡测试" "期望存在 tap_zy 虚拟网卡节点" "未发现 tap_zy 节点" "TUN/TAP 模块未加载，或启动配置错误"
fi

echo "=================================================="
echo "               资源 M300 测试结束"
echo "=================================================="
