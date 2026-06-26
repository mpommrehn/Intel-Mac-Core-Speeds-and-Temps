import AppKit
import SwiftUI

private let summaryColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
private let coreColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

private enum LayoutMetrics {
    static let windowWidth: CGFloat = 900
    static let padding: CGFloat = 14
    static let sectionSpacing: CGFloat = 10
    static let headerHeight: CGFloat = 40
    static let bannerHeight: CGFloat = 56
    static let summaryCardRowHeight: CGFloat = 52
    static let summaryCardRowPadding: CGFloat = 12
    static let summaryCardRowCount: CGFloat = 4
    static let summaryInnerSpacing: CGFloat = 8
    static let summaryInnerGapCount: CGFloat = 4
    static let sparklineHeight: CGFloat = 198
    static let coolingRowHeight: CGFloat = 58
    static let summaryMetricsHeight: CGFloat =
        ((summaryCardRowHeight + summaryCardRowPadding) * summaryCardRowCount)
        + sparklineHeight
        + (summaryInnerSpacing * summaryInnerGapCount)
    static let adminLineHeight: CGFloat = 60
    static let transportLineHeight: CGFloat = 30
    static let coreGridHeight: CGFloat = 234
    static let footerHeight: CGFloat = 48
    static let fanCardWidth: CGFloat = 84

    static func windowHeight(showAdminPrompt: Bool) -> CGFloat {
        let admin = showAdminPrompt ? adminLineHeight : 0
        let sectionCount: CGFloat = showAdminPrompt ? 8 : 7
        let sections = headerHeight
            + bannerHeight
            + summaryMetricsHeight
            + coolingRowHeight
            + admin
            + transportLineHeight
            + coreGridHeight
            + footerHeight
        let gaps = sectionSpacing * (sectionCount - 1)
        return sections + gaps + (padding * 2)
    }
}

private enum MetricColors {
    static let green = Color(red: 0.12, green: 0.74, blue: 0.32)
    static let yellow = Color(red: 0.92, green: 0.76, blue: 0.04)
    static let orange = Color(red: 0.94, green: 0.45, blue: 0.10)
    static let red = Color(red: 0.90, green: 0.22, blue: 0.22)
    static let blue = Color(red: 0.20, green: 0.48, blue: 0.96)
    static let purple = Color(red: 0.55, green: 0.28, blue: 0.92)
    static let teal = Color(red: 0.12, green: 0.72, blue: 0.78)

    static func speed(ratio: Double) -> Color {
        if ratio < 0.45 { return red }
        if ratio < 0.65 { return orange }
        if ratio < 0.82 { return yellow }
        return green
    }

    static func load(_ utilization: Double) -> Color {
        if utilization > 0.85 { return red }
        if utilization > 0.60 { return orange }
        if utilization > 0.35 { return yellow }
        return green
    }

    static func temp(_ celsius: Double) -> Color {
        if celsius >= 90 { return red }
        if celsius >= 75 { return orange }
        if celsius >= 60 { return yellow }
        return green
    }

    static func performance(_ state: PerformanceState) -> Color {
        switch state {
        case .normal: return green
        case .idleSaving: return blue
        case .warm: return yellow
        case .throttled: return orange
        case .severe: return red
        }
    }
}

struct ContentView: View {
    @StateObject private var viewModel = CoreFrequencyViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.sectionSpacing) {
            header
            performanceBannerSlot
            summaryGrid
            coolingRow
            adminAccessLine
            transportLine
            coreGrid
            footer
        }
        .padding(LayoutMetrics.padding)
        .frame(width: LayoutMetrics.windowWidth, height: windowHeight, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor), Color(nsColor: .controlBackgroundColor)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .background(WindowFrameSetter(size: NSSize(width: LayoutMetrics.windowWidth, height: windowHeight)))
        .windowTitle("CPU Core Speeds and Temperatures")
        .onAppear {
            viewModel.start()
        }
        .onDisappear {
            viewModel.shutdownHelper()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("CPU Core Speeds and Temperatures")
                .font(.system(size: 22, weight: .bold, design: .rounded))
            Text(viewModel.cpuBrand)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(height: LayoutMetrics.headerHeight, alignment: .topLeading)
    }

    private var performanceBannerSlot: some View {
        ZStack(alignment: .leading) {
            Color.clear
            if viewModel.hasAccess && viewModel.performanceState.isThermalConcern {
                HStack(spacing: 10) {
                    Image(systemName: viewModel.performanceState == .severe ? "exclamationmark.triangle.fill" : "thermometer.sun.fill")
                        .font(.title3)
                        .foregroundStyle(performanceColor)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.performanceState.headline)
                            .font(.subheadline.weight(.bold))
                        Text(viewModel.performanceState.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Package \(formattedMHz(viewModel.packageMHz))")
                            .font(.caption.monospacedDigit().weight(.semibold))
                        Text("Lowest core \(formattedMHz(viewModel.minCoreMHz))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(performanceColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(performanceColor.opacity(0.35), lineWidth: 1)
                )
                .transition(.opacity)
            }
        }
        .frame(height: LayoutMetrics.bannerHeight, alignment: .leading)
        .clipped()
        .animation(.easeInOut(duration: 0.2), value: viewModel.performanceState)
    }

    private var performanceColor: Color {
        MetricColors.performance(viewModel.performanceState)
    }

    private var windowHeight: CGFloat {
        LayoutMetrics.windowHeight(showAdminPrompt: !viewModel.hasAccess)
    }

    private var summaryGrid: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: summaryColumns, spacing: 8) {
                CompactCard(title: "Package", value: formattedMHz(viewModel.packageMHz), caption: "avg")
                CompactCard(title: "Base", value: formattedMHz(viewModel.baseMHz), caption: "rated")
                CompactCard(title: "Turbo", value: formattedMHz(viewModel.maxTurboMHz), caption: "peak")
                CompactCard(
                    title: "Cores",
                    value: "\(viewModel.physicalCoreCount)P/\(viewModel.logicalCoreCount)L",
                    caption: "Phys/Log"
                )
                PerformanceStatusCard(
                    state: viewModel.performanceState,
                    packageMHz: viewModel.packageMHz,
                    baseMHz: viewModel.baseMHz,
                    minCoreMHz: viewModel.minCoreMHz,
                    coresBelowBase: viewModel.coresBelowBaseCount
                )
            }

            PackageSparkline(
                history: viewModel.visibleThrottleHistory,
                timeScale: viewModel.sparklineTimeScale,
                baseMHz: viewModel.baseMHz,
                maxMHz: max(viewModel.maxTurboMHz, viewModel.baseMHz),
                gpuMaxMHz: viewModel.gpuDiscreteMaxMHz,
                alwaysShowIgpu: viewModel.isIntel,
                onTimeScaleChange: { viewModel.sparklineTimeScale = $0 }
            )

            LazyVGrid(columns: summaryColumns, spacing: 8) {
                CompactCard(title: "CPU Avg", value: formattedTemp(viewModel.cpuAverageTempC), caption: "average")
                CompactCard(title: "CPU Prox", value: formattedTemp(viewModel.cpuProximityTempC), caption: "package")
                CompactCard(
                    title: "CPU Max",
                    value: formattedTemp(viewModel.cpuMaxTempC),
                    caption: "PECI pkg · hotter than cores"
                )
                CompactCard(
                    title: viewModel.gpuDiscreteName,
                    value: formattedTemp(viewModel.gpuDiscreteTempC),
                    caption: "dGPU temp"
                )
                CompactCard(title: "GPU Prox", value: formattedTemp(viewModel.gpuProximityTempC), caption: "zone")
            }

            LazyVGrid(columns: summaryColumns, spacing: 8) {
                CompactCard(
                    title: "AMD Clock",
                    value: formattedMHz(viewModel.gpuDiscreteClockMHz ?? 0),
                    caption: "dGPU core"
                )
                CompactCard(
                    title: "AMD Load",
                    value: formattedPercent(viewModel.gpuDiscreteUtilization),
                    caption: "dGPU util"
                )
                CompactCard(
                    title: "AMD Power",
                    value: formattedWatts(viewModel.gpuDiscretePowerW),
                    caption: "dGPU draw"
                )
                CompactCard(
                    title: "iGPU Load",
                    value: formattedPercent(viewModel.gpuIntegratedUtilization),
                    caption: "Intel UHD"
                )
                GPUStatusCard(
                    powerState: viewModel.gpuPowerState
                )
            }

            LazyVGrid(columns: summaryColumns, spacing: 8) {
                CompactCard(
                    title: "System DC",
                    value: formattedWatts(viewModel.systemPowerW),
                    caption: viewModel.systemOnAC ? "whole laptop" : "on battery"
                )
                CompactCard(
                    title: "Wall Est",
                    value: formattedWatts(viewModel.wallPowerW),
                    caption: formattedCostPerHour(viewModel.wallPowerW)
                )
                CompactCard(
                    title: "CPU Package",
                    value: formattedWatts(viewModel.cpuPackagePowerW),
                    caption: viewModel.packagePowerAvailable ? "Intel RAPL" : "needs admin"
                )
                CompactCard(
                    title: "iGPU (GT)",
                    value: formattedWatts(viewModel.igpuPowerW),
                    caption: viewModel.packagePowerAvailable ? "UHD 630" : "needs admin"
                )
                PowerLimitsCard(
                    limits: viewModel.cpuActiveLimits,
                    available: viewModel.packagePowerAvailable
                )
            }

        }
        .frame(height: LayoutMetrics.summaryMetricsHeight, alignment: .top)
        .clipped()
    }

    private var coolingRow: some View {
        CoolingRowB(
            fans: viewModel.fans,
            performanceState: viewModel.performanceState,
            packageMHz: viewModel.packageMHz,
            baseMHz: viewModel.baseMHz,
            cpuMaxTempC: viewModel.cpuMaxTempC,
            averageUtilization: viewModel.averageThreadUtilization,
            peakUtilization: viewModel.peakThreadUtilization
        )
        .frame(height: LayoutMetrics.coolingRowHeight, alignment: .top)
    }

    @ViewBuilder
    private var adminAccessLine: some View {
        if !viewModel.hasAccess {
            adminAccessCallout
                .frame(height: LayoutMetrics.adminLineHeight, alignment: .leading)
                .transition(.opacity)
                .zIndex(1)
        }
    }

    private var transportLine: some View {
        HStack(spacing: 10) {
            Button(viewModel.isMonitoring ? "Pause" : "Resume") {
                if viewModel.isMonitoring {
                    viewModel.stop()
                } else {
                    viewModel.start()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Text(viewModel.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            if viewModel.thermalAvailable {
                Text("SMC")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())
            }
        }
        .frame(height: LayoutMetrics.transportLineHeight, alignment: .leading)
    }

    private var adminAccessCallout: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Admin required for CPU frequencies")
                    .font(.caption.weight(.semibold))
                Text("Temperatures, fans, and power metrics work without admin access.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("Grant Admin Access") {
                viewModel.requestAdministratorAccess()
            }
            .buttonStyle(AlwaysBlueButtonStyle())
            .disabled(viewModel.isGrantingAccess)

            if viewModel.isGrantingAccess {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .frame(height: LayoutMetrics.adminLineHeight - 4)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .systemBlue).opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .systemBlue).opacity(0.40), lineWidth: 1)
        )
    }

    private var coreGrid: some View {
        LazyVGrid(columns: coreColumns, spacing: 8) {
            ForEach(viewModel.physicalCores) { core in
                PhysicalCoreCard(
                    core: core,
                    maxMHz: max(viewModel.maxTurboMHz, viewModel.baseMHz),
                    baseMHz: viewModel.baseMHz,
                    showThrottleBadge: viewModel.performanceState.isThermalConcern
                )
            }
        }
        .frame(height: LayoutMetrics.coreGridHeight, alignment: .top)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Updated \(viewModel.lastUpdated.formatted(date: .omitted, time: .standard))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(AppVersion.label)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                if viewModel.isIntel {
                    Text("Intel XCPM + SMC")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.thinMaterial, in: Capsule())
                }
            }
            if viewModel.isMonitoring && viewModel.calibrationRecordingEnabled {
                Text("Calibration CSV: \(viewModel.calibrationLogURL?.path ?? CalibrationRecorder.dailyFileURL().path)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .frame(height: LayoutMetrics.footerHeight, alignment: .leading)
    }

    private func formattedMHz(_ value: Double) -> String {
        guard value > 0 else { return "—" }
        return String(format: "%.0f MHz", value)
    }

    private func formattedTemp(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.0f°C", value)
    }

    private func formattedPercent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.0f%%", value)
    }

    private func formattedWatts(_ value: Double?) -> String {
        guard let value, value > 0 else { return "—" }
        return String(format: "%.0f W", value)
    }

    private func formattedCostPerHour(_ watts: Double?) -> String {
        guard let watts, watts > 0 else { return "@ $0.30/kWh" }
        let dollarsPerHour = (watts / 1000.0) * 0.30
        return String(format: "~$%.2f/hr @ $0.30/kWh", dollarsPerHour)
    }
}

private struct WindowTitleSetter: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            view.window?.title = title
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            nsView.window?.title = title
        }
    }
}

private struct WindowFrameSetter: NSViewRepresentable {
    let size: NSSize

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            applySize(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            applySize(to: nsView.window)
        }
    }

    private func applySize(to window: NSWindow?) {
        guard let window else { return }
        window.contentMinSize = size
        window.contentMaxSize = size
        window.setContentSize(size)
    }
}

private extension View {
    func windowTitle(_ title: String) -> some View {
        background(WindowTitleSetter(title: title))
    }
}

private struct AlwaysBlueButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(.white)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isEnabled ? Color(nsColor: .systemBlue) : Color(nsColor: .systemGray))
                    .opacity(configuration.isPressed ? 0.82 : 1.0)
            )
    }
}

private struct CompactCard: View {
    let title: String
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(caption)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct PerformanceStatusCard: View {
    let state: PerformanceState
    let packageMHz: Double
    let baseMHz: Double
    let minCoreMHz: Double
    let coresBelowBase: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("STATUS")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
            Text(state.headline)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(statusColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(statusCaption)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(statusColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(statusColor.opacity(0.28), lineWidth: 1)
        )
    }

    private var statusColor: Color {
        MetricColors.performance(state)
    }

    private var statusCaption: String {
        guard baseMHz > 0, packageMHz > 0 else { return "awaiting data" }
        let pct = Int((packageMHz / baseMHz) * 100)
        switch state {
        case .idleSaving:
            return "\(pct)% of base · low demand"
        case .throttled, .severe:
            return "\(pct)% of base · load wants more"
        default:
            if coresBelowBase > 0 {
                return "\(pct)% of base · \(coresBelowBase) cores low"
            }
            return "\(pct)% of base speed"
        }
    }
}

private struct PackageSparkline: View {
    let history: [ThrottleHistorySample]
    let timeScale: SparklineTimeScale
    let baseMHz: Double
    let maxMHz: Double
    let gpuMaxMHz: Double
    var alwaysShowIgpu = false
    let onTimeScaleChange: (SparklineTimeScale) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text("THROTTLE HISTORY")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)

                Picker("Window", selection: Binding(
                    get: { timeScale },
                    set: { onTimeScaleChange($0) }
                )) {
                    ForEach(SparklineTimeScale.allCases) { scale in
                        Text(scale.rawValue).tag(scale)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 220)

                Spacer()

                if let stats = windowStats, baseMHz > 0 {
                    Text(String(format: "avg %.0f%% base · peak load %.0f%%", stats.avgPct, stats.peakUtilPct))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if history.count < 2 {
                Text("Collecting \(timeScale.label) throttle history…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    sparklineRow(
                        label: "CPU MHz",
                        values: [history.map(\.packageMHz), history.map(\.minCoreMHz)],
                        colors: [MetricColors.blue, MetricColors.orange.opacity(0.85)],
                        lineWidths: [1.6, 1.2],
                        minValue: cpuSparkMin,
                        maxValue: cpuSparkMax,
                        referenceRatios: baseMHz > 0 ? [baseMHz / max(cpuSparkMax, 1)] : [],
                        referenceStyle: .base
                    )

                    if showsGpuTrace {
                        sparklineRow(
                            label: "AMD MHz",
                            values: [gpuClockSeries],
                            colors: [MetricColors.purple],
                            lineWidths: [1.4],
                            minValue: gpuSparkMin,
                            maxValue: gpuSparkMax,
                            referenceRatios: [gpuLimitRatio],
                            referenceStyle: .limit
                        )
                    }

                    if showsIgpuTrace {
                        sparklineRow(
                            label: "iGPU %",
                            values: [igpuUtilSeries],
                            colors: [MetricColors.teal],
                            lineWidths: [1.4],
                            minValue: 0,
                            maxValue: 100,
                            referenceRatios: [0.20],
                            referenceStyle: .busy
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 12) {
                        LegendDot(color: MetricColors.blue, label: "Package")
                        LegendDot(color: MetricColors.orange, label: "Lowest core")
                        if showsGpuTrace {
                            LegendDot(color: MetricColors.purple, label: "AMD clock")
                        }
                        if showsIgpuTrace {
                            LegendDot(color: MetricColors.teal, label: "iGPU %")
                        }
                        if baseMHz > 0 {
                            Text(String(format: "Base %.0f MHz", baseMHz))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(throttleExplanation)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .frame(height: LayoutMetrics.sparklineHeight)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private enum SparklineReferenceStyle {
        case base
        case limit
        case busy
    }

    private func sparklineRow(
        label: String,
        values: [[Double]],
        colors: [Color],
        lineWidths: [CGFloat],
        minValue: Double,
        maxValue: Double,
        referenceRatios: [Double],
        referenceStyle: SparklineReferenceStyle = .base
    ) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 7, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 44, alignment: .trailing)

            ZStack {
                ForEach(referenceRatios.indices, id: \.self) { index in
                    BaseReferenceLine(ratio: referenceRatios[index])
                        .stroke(
                            referenceLineColor(style: referenceStyle),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                        )
                }

                ForEach(values.indices, id: \.self) { index in
                    SparklineShape(
                        values: values[index],
                        minValue: minValue,
                        maxValue: maxValue
                    )
                    .stroke(
                        colors[index],
                        style: StrokeStyle(lineWidth: lineWidths[index], lineJoin: .round)
                    )
                }
            }
            .frame(height: 20)
        }
    }

    private func referenceLineColor(style: SparklineReferenceStyle) -> Color {
        switch style {
        case .base: return Color.primary.opacity(0.18)
        case .limit: return MetricColors.orange.opacity(0.35)
        case .busy: return MetricColors.teal.opacity(0.30)
        }
    }

    private var throttleExplanation: String {
        var parts = [
            "Time runs left→right (right = now, \(timeScale.label) window).",
            "CPU chart: vertical scale is MHz (auto-fit). Blue = package average, orange = slowest core; dashed = base.",
            "Idle saving: both lines sit low while peak load stays under ~18%. Soft-cap/throttle: both drop together with load still high, or orange lags below blue.",
        ]
        if showsIgpuTrace {
            parts.append(
                "iGPU % chart: teal = Intel UHD utilization (0–100%). Dashed ≈20% = often compositing/display work. High iGPU with low AMD MHz is normal — macOS routes the screen through UHD while the dGPU sleeps or is heat-capped."
            )
        }
        if showsGpuTrace {
            let limitMHz = Int(gpuMaxMHz * 0.35)
            parts.append(
                "AMD chart: purple = dGPU core MHz; orange dash ≈ \(limitMHz) MHz (35% of max). Util high + clock below dash + watts on the power row = heat-limited GPU."
            )
        }
        return parts.joined(separator: " ")
    }

    private var showsGpuTrace: Bool {
        history.contains { ($0.gpuClockMHz ?? 0) > 0 }
    }

    private var showsIgpuTrace: Bool {
        alwaysShowIgpu || history.contains { $0.igpuUtilization != nil }
    }

    private var gpuClockSeries: [Double] {
        history.map { $0.gpuClockMHz ?? 0 }
    }

    private var igpuUtilSeries: [Double] {
        history.map { $0.igpuUtilization ?? 0 }
    }

    private var cpuSparkMin: Double {
        let values = history.flatMap { [$0.packageMHz, $0.minCoreMHz] }
        let floor = baseMHz > 0 ? baseMHz * 0.35 : 0
        return min(values.min() ?? floor, floor)
    }

    private var cpuSparkMax: Double {
        let values = history.flatMap { [$0.packageMHz, $0.minCoreMHz] }
        return max(maxMHz, values.max() ?? maxMHz, baseMHz)
    }

    private var gpuSparkMin: Double {
        let values = gpuClockSeries.filter { $0 > 0 }
        let floor = gpuMaxMHz > 0 ? gpuMaxMHz * 0.05 : 0
        return min(values.min() ?? floor, floor)
    }

    private var gpuSparkMax: Double {
        max(gpuMaxMHz, gpuClockSeries.max() ?? gpuMaxMHz, 1)
    }

    private var gpuLimitRatio: Double {
        guard gpuSparkMax > 0 else { return 0 }
        return (gpuMaxMHz * 0.35) / gpuSparkMax
    }

    private var windowStats: (avgPct: Double, peakUtilPct: Double)? {
        guard baseMHz > 0, !history.isEmpty else { return nil }
        let packages = history.map(\.packageMHz)
        let avg = packages.reduce(0, +) / Double(packages.count)
        let peakUtil = history.map(\.peakUtilization).max() ?? 0
        return ((avg / baseMHz) * 100, peakUtil * 100)
    }
}

private struct LegendDot: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 8))
                .foregroundStyle(.secondary)
        }
    }
}

private struct BaseReferenceLine: Shape {
    let ratio: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let y = rect.maxY - CGFloat(min(max(ratio, 0), 1)) * rect.height
        path.move(to: CGPoint(x: rect.minX, y: y))
        path.addLine(to: CGPoint(x: rect.maxX, y: y))
        return path
    }
}

private struct SparklineShape: Shape {
    let values: [Double]
    let minValue: Double
    let maxValue: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }

        let range = max(maxValue - minValue, 1)
        let stepX = rect.width / CGFloat(values.count - 1)

        for (index, value) in values.enumerated() {
            let x = CGFloat(index) * stepX
            let normalized = (value - minValue) / range
            let y = rect.maxY - CGFloat(normalized) * rect.height
            let point = CGPoint(x: x, y: y)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}

private struct PowerLimitsCard: View {
    let limits: String
    let available: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("CPU LIMITS")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
            Text(displayValue)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(displayColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(displayCaption)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(displayColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(displayColor.opacity(0.28), lineWidth: 1)
        )
    }

    private var displayValue: String {
        if !available {
            return "—"
        }
        return limits.isEmpty ? "None" : limits
    }

    private var displayCaption: String {
        if !available {
            return "needs admin"
        }
        return limits.isEmpty ? "no active cap" : "powermetrics plimits"
    }

    private var displayColor: Color {
        if !available {
            return .secondary
        }
        return limits.isEmpty ? MetricColors.green : MetricColors.orange
    }
}

private struct GPUStatusCard: View {
    let powerState: GPUPowerState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("GPU STATUS")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
            Text(powerState.headline)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(statusColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(powerState.detail)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(statusColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(statusColor.opacity(0.28), lineWidth: 1)
        )
    }

    private var statusColor: Color {
        switch powerState {
        case .unavailable: return .secondary
        case .asleep, .idle: return MetricColors.blue
        case .active: return MetricColors.green
        case .limited: return MetricColors.orange
        }
    }
}

private struct CoolingRowB: View {
    let fans: [FanReading]
    let performanceState: PerformanceState
    let packageMHz: Double
    let baseMHz: Double
    let cpuMaxTempC: Double?
    let averageUtilization: Double
    let peakUtilization: Double

    var body: some View {
        HStack(spacing: 8) {
            if let left = fans.first {
                FanMiniCard(fan: left)
            } else {
                FanMiniCard(fan: FanReading(id: 0, label: "Left", rpm: 0, maxRPM: 6000))
            }

            if fans.count > 1 {
                FanMiniCard(fan: fans[1])
            } else {
                FanMiniCard(fan: FanReading(id: 1, label: "Right", rpm: 0, maxRPM: 6000))
            }

            ThrottleAdviceCard(
                performanceState: performanceState,
                packageMHz: packageMHz,
                baseMHz: baseMHz,
                cpuMaxTempC: cpuMaxTempC,
                fans: fans,
                averageUtilization: averageUtilization,
                peakUtilization: peakUtilization
            )
        }
        .frame(height: LayoutMetrics.coolingRowHeight, alignment: .top)
    }
}

private struct FanMiniCard: View {
    let fan: FanReading

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(fan.label.uppercased()) FAN")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
            Text(fan.rpm > 0 ? String(format: "%.0f", fan.rpm) : "—")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(fanCaption)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .frame(width: LayoutMetrics.fanCardWidth, height: LayoutMetrics.coolingRowHeight - 12, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var fanCaption: String {
        guard fan.rpm > 0, fan.maxRPM > 0 else { return "RPM" }
        let pct = Int(fan.percentOfMax * 100)
        return "\(pct)% of max"
    }
}

private struct ThrottleAdviceCard: View {
    let performanceState: PerformanceState
    let packageMHz: Double
    let baseMHz: Double
    let cpuMaxTempC: Double?
    let fans: [FanReading]
    let averageUtilization: Double
    let peakUtilization: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("WHAT TO DO")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
            Text(headline)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(MetricColors.performance(performanceState))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .minimumScaleFactor(0.9)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .clipped()
    }

    private var headline: String {
        switch performanceState {
        case .idleSaving:
            return "Low clocks are normal right now"
        case .severe, .throttled:
            return fansAtMax ? "Reduce load — fans already maxed" : "Reduce load or raise cooling"
        case .warm:
            return fansAtMax ? "Watch for lag — fans maxed" : "Watch for typing lag"
        case .normal:
            return fansAtMax ? "Fans maxed — thermals tight" : "Performance looks normal"
        }
    }

    private var detail: String {
        if performanceState == .idleSaving {
            return "Peak load is only \(Int(peakUtilization * 100))%. AMD GPU may be asleep — that saves power, not a problem."
        }
        if isIdleThermalThrottle {
            if fansAtMax {
                return "Load is low but heat limits remain with fans at \(peakFanPercent)% of max. Let it cool or reduce background apps."
            }
            return "Load is low but temps/fans suggest heat limits. Let it cool or raise fan speed in Macs Fan Control."
        }
        if performanceState == .severe || performanceState == .throttled {
            if fansAtMax {
                return "Fans are at \(peakFanPercent)% of SMC max — only option left is quit heavy apps, unplug external display, or lower room temp."
            }
            return "Quit heavy apps. Try Macs Fan Control manual max if fans are below ~90% of max."
        }
        if performanceState == .warm {
            if let cpuMaxTempC, cpuMaxTempC >= 80 {
                if fansAtMax {
                    return "PECI package at \(Int(cpuMaxTempC))°C with fans maxed. Clocks may drop despite full cooling."
                }
                return "CPU hot at \(Int(cpuMaxTempC))°C. Clocks may drop soon."
            }
            return "Package at \(percentOfBase)% of base. Lag can appear suddenly."
        }
        if fansAtMax, let cpuMaxTempC, cpuMaxTempC >= 75 {
            return "Fans at \(peakFanPercent)% of max but temps remain warm — classic MBP16,1 behavior."
        }
        return "If UI feels slow while clocks look high, check GPU row for dGPU limits."
    }

    private var fansAtMax: Bool {
        FanReading.fansAtMax(fans)
    }

    private var peakFanPercent: Int {
        let active = fans.filter { $0.rpm > 0 && $0.maxRPM > 0 }
        guard !active.isEmpty else { return 0 }
        return Int((active.map(\.percentOfMax).max() ?? 0) * 100)
    }

    private var percentOfBase: Int {
        guard baseMHz > 0, packageMHz > 0 else { return 0 }
        return Int((packageMHz / baseMHz) * 100)
    }

    private var isIdleThermalThrottle: Bool {
        guard baseMHz > 0, packageMHz > 0 else { return false }
        let hot = (cpuMaxTempC ?? 0) >= 85
        let fansMaxed = FanReading.fansAtMax(fans)
        return averageUtilization < 0.20 && packageMHz < baseMHz * 0.85 && (hot || fansMaxed)
    }
}

private struct PhysicalCoreCard: View {
    let core: PhysicalCore
    let maxMHz: Double
    let baseMHz: Double
    let showThrottleBadge: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Core \(core.id)")
                    .font(.caption.weight(.semibold))
                Spacer()
                if let temp = core.temperatureCelsius {
                    Text(String(format: "%.0f°C", temp))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(tempColor(temp))
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(String(format: "%.0f", core.megahertz))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(speedColor)
                Text("MHz")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if isCoreThrottled {
                    Text("LOW")
                        .font(.system(size: 8, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(MetricColors.orange.opacity(0.18), in: Capsule())
                        .foregroundStyle(MetricColors.orange)
                }
            }

            SpeedBar(ratio: min(core.megahertz / max(maxMHz, 1), 1.0), color: speedColor)

            HStack(spacing: 6) {
                ForEach(core.threads) { thread in
                    LoadGauge(
                        label: "T\(thread.threadIndex)",
                        utilization: thread.utilization
                    )
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isCoreThrottled ? MetricColors.orange.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var isCoreThrottled: Bool {
        guard showThrottleBadge, baseMHz > 0, core.megahertz > 0 else { return false }
        return core.peakThreadUtilization >= 0.15 && core.megahertz < baseMHz * 0.78
    }

    private var speedColor: Color {
        MetricColors.speed(ratio: core.megahertz / max(maxMHz, 1))
    }

    private func tempColor(_ temp: Double) -> Color {
        MetricColors.temp(temp)
    }
}

private struct SpeedBar: View {
    let ratio: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(color)
                    .frame(width: max(4, proxy.size.width * ratio))
            }
        }
        .frame(height: 5)
    }
}

private struct LoadGauge: View {
    let label: String
    let utilization: Double

    private let startAngle = 135.0
    private let sweepAngle = 270.0

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                GaugeArc(startAngle: startAngle, sweepAngle: sweepAngle, progress: 1.0)
                    .stroke(Color.primary.opacity(0.10), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                GaugeArc(startAngle: startAngle, sweepAngle: sweepAngle, progress: min(max(utilization, 0), 1))
                    .stroke(gaugeColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                Text("\(Int(utilization * 100))")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 44, height: 34)

            Text(label)
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private var gaugeColor: Color {
        MetricColors.load(utilization)
    }
}

private struct GaugeArc: Shape {
    let startAngle: Double
    let sweepAngle: Double
    let progress: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(startAngle),
            endAngle: .degrees(startAngle + sweepAngle * progress),
            clockwise: false
        )
        return path
    }
}