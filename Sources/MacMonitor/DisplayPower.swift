import CoreGraphics
import Foundation

/// 显示器功耗：外接屏无法从 macOS 读到功率（DDC 只暴露亮度/输入源），按型号规格 + 工作状态估算
enum DisplayPower {
    static let model = "雷鸟 27U7A"

    /// 规格：27" 4K 80Hz、180 分区 Mini LED、峰值 800 nit、HDR600、内置 2×3 W、USB-C 65W PD
    /// 官方没公布典型功耗，按其电源适配器与同规格 Mini LED 机型推算：桌面 SDR 约 30–35 W
    /// 能效标识：能源效率 2.7 cd/W（GB 21520—2023 高性能 LCD 显示器 1 级线正好是 2.7）
    static let energyEfficiency: Double = 2.7
    /// 27" 16:9 有效发光面积：597.9 mm × 336.3 mm ≈ 0.2011 m²
    static let activeArea: Double = 0.2011

    static let defaultWatts: Double = 32
    static let presets: [Double] = [20, 25, 32, 45, 60]
    static let standbyWatts: Double = 0.5

    /// 由标识反推：P = S × L / Eff（L 为出厂设置、亮度/对比度最大时的屏幕亮度）
    static func labeledWatts(luminance: Double) -> Double {
        activeArea * luminance / energyEfficiency
    }

    /// 反过来：当前设定功率对应的等效亮度
    static func impliedLuminance(for watts: Double) -> Double {
        watts * energyEfficiency / activeArea
    }

    static var isAsleep: Bool {
        CGDisplayIsAsleep(CGMainDisplayID()) != 0
    }

    /// 当前估算功率：亮屏用设定值，睡眠只算待机
    static func watts(_ configured: Double) -> Double {
        isAsleep ? standbyWatts : configured
    }
}

/// 轻量偏好存储（UserDefaults）
enum Settings {
    private static let monitorOnKey = "monitorPowerEnabled"
    private static let monitorWattKey = "monitorPowerWatts"

    static var monitorEnabled: Bool {
        get {
            UserDefaults.standard.object(forKey: monitorOnKey) as? Bool ?? true
        }
        set { UserDefaults.standard.set(newValue, forKey: monitorOnKey) }
    }

    static var monitorWatts: Double {
        get {
            let v = UserDefaults.standard.double(forKey: monitorWattKey)
            return v > 0 ? v : DisplayPower.defaultWatts
        }
        set { UserDefaults.standard.set(newValue, forKey: monitorWattKey) }
    }
}
