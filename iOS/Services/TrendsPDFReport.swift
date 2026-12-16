import Foundation
import TrackerCore
import UIKit

/// A vector PDF built from the same paired observations as the on-screen trends.
/// The caller supplies the selected date range. No diary notes or raw samples
/// are copied into the document or its metadata.
@MainActor
enum TrendsPDFReport {
    enum ReportError: LocalizedError {
        case invalidTimeZone
        case emptyDocument

        var errorDescription: String? {
            switch self {
            case .invalidTimeZone: return "The report time zone could not be read."
            case .emptyDocument: return "The PDF report could not be created."
            }
        }
    }

    static func make(
        entries: [DailyEntry],
        health: [HealthDay],
        x: ScatterAxis,
        y: ScatterAxis,
        rangeTitle: String,
        timeZoneID: String
    ) throws -> Data {
        guard let timeZone = TimeZone(identifier: timeZoneID) else {
            throw ReportError.invalidTimeZone
        }
        let metrics = Metric.allCases
        let comparisons = metrics.map { Comparison.compare(metric: $0, entries: entries, health: health) }
        let scatter = ScatterAnalysis(x: x, y: y, entries: entries, health: health)
        let dayKeys = Set(entries.map(\.dayKey) + health.map(\.dayKey))
            .filter { DayKey.date(for: $0, timeZone: timeZone) != nil }.sorted()
        let period: String
        if let first = dayKeys.first, let last = dayKeys.last {
            period = first == last ? first : "\(first) to \(last)"
        } else {
            period = "No recorded dates in this selection"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm zzz"
        let generated = formatter.string(from: Date())
        let pageCount = 2 + (metrics.count + 1) / 2
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "Health & drinks - personal trends",
            kCGPDFContextCreator as String: "Daily Balance"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds, format: format)
        let data = renderer.pdfData { context in
            var page = 1
            context.beginPage()
            drawCover(period: period, rangeTitle: rangeTitle, timeZoneID: timeZoneID,
                      generated: generated, recordedDays: dayKeys.count)
            drawFooter(page: page, count: pageCount)

            for offset in stride(from: 0, to: metrics.count, by: 2) {
                page += 1
                context.beginPage()
                drawPageHeader(title: "Zero drinks vs drinking", subtitle: period)
                for slot in 0..<2 where offset + slot < metrics.count {
                    let index = offset + slot
                    drawComparison(metric: metrics[index], comparison: comparisons[index],
                                   originY: 112 + CGFloat(slot) * 306, context: context.cgContext)
                }
                drawFooter(page: page, count: pageCount)
            }

            page += 1
            context.beginPage()
            drawPageHeader(title: "Selected XY scatter", subtitle: period)
            drawScatter(scatter, x: x, y: y, context: context.cgContext)
            drawFooter(page: page, count: pageCount)
        }
        guard !data.isEmpty else { throw ReportError.emptyDocument }
        return data
    }

    private static let pageBounds = CGRect(x: 0, y: 0, width: 612, height: 792)
    private static let ink = UIColor(red: 0.10, green: 0.18, blue: 0.24, alpha: 1)
    private static let secondary = UIColor(red: 0.33, green: 0.39, blue: 0.43, alpha: 1)
    private static let rule = UIColor(red: 0.84, green: 0.88, blue: 0.90, alpha: 1)
    private static let zeroColor = UIColor(red: 0.08, green: 0.43, blue: 0.45, alpha: 1)
    private static let drinkingColor = UIColor(red: 0.75, green: 0.37, blue: 0.16, alpha: 1)

    private static func drawCover(period: String, rangeTitle: String, timeZoneID: String,
                                  generated: String, recordedDays: Int) {
        drawText("DAILY BALANCE", rect: CGRect(x: 40, y: 44, width: 532, height: 18),
                 size: 10, weight: .semibold, color: zeroColor)
        drawText("Personal trends report", rect: CGRect(x: 40, y: 78, width: 532, height: 42),
                 size: 28, weight: .bold)
        drawText("Drinking, sleep and daily wellbeing", rect: CGRect(x: 40, y: 125, width: 532, height: 24),
                 size: 14, color: secondary)

        let metadata: [(String, String)] = [
            ("Selected range", rangeTitle),
            ("Recorded dates", period),
            ("Time zone", timeZoneID),
            ("Generated", generated),
            ("Dates represented", "\(recordedDays) unique dates across diary and health records")
        ]
        for (index, item) in metadata.enumerated() {
            let top = 178 + CGFloat(index) * 33
            drawText(item.0, rect: CGRect(x: 40, y: top, width: 125, height: 29),
                     size: 10, weight: .semibold, color: secondary)
            drawText(item.1, rect: CGRect(x: 170, y: top, width: 402, height: 29), size: 11)
        }
        drawText("How to read this report", rect: CGRect(x: 40, y: 367, width: 532, height: 26),
                 size: 17, weight: .bold)
        let explanations: [(String, String)] = [
            ("Dates and timing", "Diary dates are waking dates. Drinks refer to the preceding evening; sleep belongs to the day you wake. Apple daily HRV, resting heart rate, exercise and breathing belong to that same calendar day. Oura overnight measures remain separately labelled."),
            ("Available pairs only", "Each bar comparison uses dates with both a recorded drinks value and that metric. The scatter uses dates with both selected values. Missing values are excluded, never replaced by zero; sample counts can differ between charts."),
            ("Means and variation", "Bars show the group mean; whiskers show mean plus or minus one sample standard deviation (SD, using n - 1). SD is unavailable for fewer than two observations. Whiskers describe variation, not confidence intervals or uncertainty in the mean."),
            ("Sources and interpretation", "Apple and Oura measurements stay separate. Device scores and 1-5 ratings use recorded manual values; no score is estimated. A manual value takes priority for the same metric and date. These are personal associations, not proof that drinking caused a change.")
        ]
        var top: CGFloat = 406
        for explanation in explanations {
            drawText(explanation.0, rect: CGRect(x: 40, y: top, width: 532, height: 16),
                     size: 10.5, weight: .semibold)
            drawText(explanation.1, rect: CGRect(x: 40, y: top + 19, width: 532, height: 50),
                     size: 10, color: secondary)
            top += 80
        }
    }

    private static func drawPageHeader(title: String, subtitle: String) {
        drawText("PERSONAL TRENDS", rect: CGRect(x: 40, y: 30, width: 532, height: 16),
                 size: 9, weight: .semibold, color: zeroColor)
        drawText(title, rect: CGRect(x: 40, y: 52, width: 532, height: 29), size: 21, weight: .bold)
        drawText(subtitle, rect: CGRect(x: 40, y: 85, width: 532, height: 17), size: 10, color: secondary)
    }

    private static func drawComparison(metric: Metric, comparison: Comparison,
                                       originY: CGFloat, context: CGContext) {
        drawText(metric.title, rect: CGRect(x: 40, y: originY, width: 532, height: 22),
                 size: 14, weight: .semibold)
        drawText("\(metric.unit)  |  Mean with sample SD", rect: CGRect(x: 40, y: originY + 25, width: 532, height: 16),
                 size: 9, color: secondary)
        let plot = CGRect(x: 112, y: originY + 51, width: 428, height: 137)
        let groups = [comparison.zero, comparison.drinking]
        var values = [0.0]
        for stats in groups {
            if let mean = stats.mean, mean.isFinite {
                values.append(mean)
                if let sd = stats.standardDeviation, sd.isFinite {
                    values.append(finiteSum(mean, sd))
                    values.append(finiteSum(mean, -sd))
                }
            }
        }
        let domain = PlotDomain(values: values, includeZero: true)
        drawHorizontalGrid(domain: domain, plot: plot, context: context, ticks: 4)
        let baseline = plot.maxY - domain.fraction(0) * plot.height
        stroke(from: CGPoint(x: plot.minX, y: baseline), to: CGPoint(x: plot.maxX, y: baseline),
               color: secondary, width: 0.8, context: context)

        for (index, stats) in groups.enumerated() {
            let centerX = plot.minX + plot.width * (index == 0 ? 0.27 : 0.73)
            let color = index == 0 ? zeroColor : drinkingColor
            if let mean = stats.mean, mean.isFinite {
                let meanY = plot.maxY - domain.fraction(mean) * plot.height
                let bar = CGRect(x: centerX - 42, y: min(meanY, baseline), width: 84, height: abs(meanY - baseline))
                context.setFillColor(color.withAlphaComponent(0.85).cgColor)
                context.fill(bar)
                // A true zero mean is visibly marked, unlike an absent group.
                stroke(from: CGPoint(x: centerX - 42, y: meanY), to: CGPoint(x: centerX + 42, y: meanY),
                       color: color, width: 2, context: context)
                if let sd = stats.standardDeviation, sd.isFinite {
                    let highY = plot.maxY - domain.fraction(finiteSum(mean, sd)) * plot.height
                    let lowY = plot.maxY - domain.fraction(finiteSum(mean, -sd)) * plot.height
                    stroke(from: CGPoint(x: centerX, y: highY), to: CGPoint(x: centerX, y: lowY),
                           color: ink, width: 1.2, context: context)
                    for capY in [highY, lowY] {
                        stroke(from: CGPoint(x: centerX - 7, y: capY), to: CGPoint(x: centerX + 7, y: capY),
                               color: ink, width: 1.2, context: context)
                    }
                }
            } else {
                drawText(stats.count == 0 ? "No paired data" : "Mean unavailable",
                         rect: CGRect(x: centerX - 76, y: plot.midY - 9, width: 152, height: 20),
                         size: 10, color: secondary, alignment: .center)
            }
            drawText(index == 0 ? "0 drinks" : ">0 drinks",
                     rect: CGRect(x: centerX - 90, y: plot.maxY + 7, width: 180, height: 17),
                     size: 10, weight: .semibold, alignment: .center)
            drawText("n = \(stats.count)   |   Mean: \(number(stats.mean))",
                     rect: CGRect(x: centerX - 105, y: plot.maxY + 29, width: 210, height: 17),
                     size: 10, alignment: .center)
            drawText("Sample SD: \(number(stats.standardDeviation))",
                     rect: CGRect(x: centerX - 105, y: plot.maxY + 48, width: 210, height: 17),
                     size: 9, color: secondary, alignment: .center)
        }
        let smallGroup = groups.contains { $0.count > 0 && $0.count < 5 }
        let note = smallGroup
            ? "Small groups (n < 5) can be unstable. SD needs n >= 2; unavailable means missing."
            : "Unavailable means missing; SD needs n >= 2. Groups are based on the preceding evening."
        drawText(note,
                 rect: CGRect(x: 40, y: originY + 265, width: 532, height: 17), size: 8.5, color: secondary)
        stroke(from: CGPoint(x: 40, y: originY + 291), to: CGPoint(x: 572, y: originY + 291),
               color: rule, width: 0.6, context: context)
    }

    private static func drawScatter(_ analysis: ScatterAnalysis, x: ScatterAxis, y: ScatterAxis,
                                    context: CGContext) {
        let points = analysis.points.filter { $0.x.isFinite && $0.y.isFinite }
        drawText("X: \(x.title) (\(x.unit))", rect: CGRect(x: 40, y: 115, width: 532, height: 21),
                 size: 12, weight: .semibold)
        drawText("Y: \(y.title) (\(y.unit))", rect: CGRect(x: 40, y: 140, width: 532, height: 21),
                 size: 12, weight: .semibold)
        let r = analysis.correlation.flatMap { $0.isFinite ? $0 : nil }
        let correlation = r.map { String(format: "%.3f", $0) } ?? "unavailable"
        drawText("Paired dates: \(points.count)    |    Pearson r: \(correlation)",
                 rect: CGRect(x: 40, y: 174, width: 532, height: 24), size: 12, weight: .semibold)

        let plot = CGRect(x: 112, y: 230, width: 428, height: 300)
        if points.isEmpty {
            context.setStrokeColor(rule.cgColor)
            context.setLineWidth(0.8)
            context.stroke(plot)
            drawText("No paired observations", rect: CGRect(x: plot.minX + 20, y: plot.midY - 23,
                                                          width: plot.width - 40, height: 25),
                     size: 16, weight: .semibold, alignment: .center)
            drawText("Record both selected values on the same date to show points.",
                     rect: CGRect(x: plot.minX + 20, y: plot.midY + 9, width: plot.width - 40, height: 40),
                     size: 10, color: secondary, alignment: .center)
        } else {
            let xDomain = PlotDomain(values: points.map(\.x), includeZero: false)
            let yDomain = PlotDomain(values: points.map(\.y), includeZero: false)
            drawHorizontalGrid(domain: yDomain, plot: plot, context: context, ticks: 5)
            for tick in 0...4 {
                let fraction = CGFloat(tick) / 4
                let location = plot.minX + fraction * plot.width
                stroke(from: CGPoint(x: location, y: plot.minY), to: CGPoint(x: location, y: plot.maxY),
                       color: rule, width: 0.5, context: context)
                drawText(axisNumber(xDomain.value(at: Double(fraction)), domain: xDomain, ticks: 5),
                         rect: CGRect(x: location - 43, y: plot.maxY + 8, width: 86, height: 19),
                         size: 9, color: secondary, alignment: .center)
            }
            context.saveGState()
            context.clip(to: plot.insetBy(dx: -4, dy: -4))
            for point in points {
                let location = CGPoint(x: plot.minX + xDomain.fraction(point.x) * plot.width,
                                       y: plot.maxY - yDomain.fraction(point.y) * plot.height)
                let marker = CGRect(x: location.x - 3.2, y: location.y - 3.2, width: 6.4, height: 6.4)
                context.setFillColor(zeroColor.withAlphaComponent(0.6).cgColor)
                context.fillEllipse(in: marker)
                context.setStrokeColor(zeroColor.cgColor)
                context.setLineWidth(0.6)
                context.strokeEllipse(in: marker)
            }
            context.restoreGState()
        }
        drawText("\(x.title) (\(x.unit))", rect: CGRect(x: 80, y: 567, width: 492, height: 22),
                 size: 11, weight: .semibold, alignment: .center)
        // Rotate a real text label; the PDF retains searchable axis titles.
        context.saveGState()
        context.translateBy(x: 32, y: plot.midY)
        context.rotate(by: -.pi / 2)
        drawText("\(y.title) (\(y.unit))", rect: CGRect(x: -150, y: -12, width: 300, height: 24),
                 size: 10, weight: .semibold, alignment: .center)
        context.restoreGState()

        let pairedDates = points.map(\.dayKey).sorted()
        let pairedPeriod: String
        if let first = pairedDates.first, let last = pairedDates.last {
            pairedPeriod = first == last ? first : "\(first) to \(last)"
        } else { pairedPeriod = "unavailable" }
        drawText("Paired date span: \(pairedPeriod)", rect: CGRect(x: 40, y: 612, width: 532, height: 18),
                 size: 10, weight: .semibold)
        drawText("One point represents one date; identical pairs can overlap. Pearson r describes a linear association, not causation. It is unavailable with fewer than three pairs or no variation in either axis. A small sample, outliers and repeated daily patterns can make r misleading.",
                 rect: CGRect(x: 40, y: 640, width: 532, height: 53), size: 10, color: secondary)
        drawText("Drinks describe the preceding evening; other values align by the recorded waking/calendar date.",
                 rect: CGRect(x: 40, y: 704, width: 532, height: 26), size: 9, color: secondary)
    }

    private static func drawHorizontalGrid(domain: PlotDomain, plot: CGRect,
                                           context: CGContext, ticks: Int) {
        for tick in 0..<ticks {
            let fraction = CGFloat(tick) / CGFloat(ticks - 1)
            let location = plot.maxY - fraction * plot.height
            stroke(from: CGPoint(x: plot.minX, y: location), to: CGPoint(x: plot.maxX, y: location),
                   color: rule, width: 0.5, context: context)
            drawText(axisNumber(domain.value(at: Double(fraction)), domain: domain, ticks: ticks),
                     rect: CGRect(x: 53, y: location - 7, width: 51, height: 17),
                     size: 8.5, color: secondary, alignment: .right)
        }
    }

    private static func drawFooter(page: Int, count: Int) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        stroke(from: CGPoint(x: 40, y: 745), to: CGPoint(x: 572, y: 745), color: rule, width: 0.6, context: context)
        drawText("Private health summary. Notes and raw Health samples are not included.",
                 rect: CGRect(x: 40, y: 754, width: 455, height: 17), size: 8, color: secondary)
        drawText("\(page) / \(count)", rect: CGRect(x: 500, y: 754, width: 72, height: 17),
                 size: 8, color: secondary, alignment: .right)
    }

    private static func drawText(_ text: String, rect: CGRect, size: CGFloat,
                                 weight: UIFont.Weight = .regular, color: UIColor? = nil,
                                 alignment: NSTextAlignment = .left) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = 2
        (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading],
                               attributes: [.font: UIFont.systemFont(ofSize: size, weight: weight),
                                            .foregroundColor: color ?? ink,
                                            .paragraphStyle: paragraph], context: nil)
    }

    private static func stroke(from start: CGPoint, to end: CGPoint, color: UIColor,
                               width: CGFloat, context: CGContext) {
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()
    }

    private static func number(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "unavailable" }
        if value != 0 && (abs(value) >= 1_000_000 || abs(value) < 0.001) {
            return String(format: "%.2e", value)
        }
        return String(format: "%.1f", value == 0 ? 0 : value)
    }

    private static func axisNumber(_ value: Double, domain: PlotDomain, ticks: Int) -> String {
        let step = (domain.upper - domain.lower) / Double(max(1, ticks - 1)) * domain.scale
        guard step.isFinite, step > 0 else { return number(value) }
        // Keep close measurements distinguishable, e.g. breathing rates 14.01
        // and 14.03, instead of labelling every tick as 14.0.
        let decimals = Int(min(6, max(0, ceil(-log10(step)))))
        if value != 0 && (abs(value) >= 1_000_000 || abs(value) < 0.000001) {
            return String(format: "%.3e", value)
        }
        return String(format: "%.*f", decimals, value == 0 ? 0 : value)
    }

    private static func finiteSum(_ lhs: Double, _ rhs: Double) -> Double {
        let result = lhs + rhs
        if result.isFinite { return result }
        return result.sign == .minus ? -Double.greatestFiniteMagnitude : Double.greatestFiniteMagnitude
    }

    /// Work in scaled coordinates so a finite extreme or a constant axis cannot
    /// create an infinite span, a division by zero, or an invalid drawing rect.
    private struct PlotDomain {
        let scale: Double
        let lower: Double
        let upper: Double

        init(values: [Double], includeZero: Bool) {
            let finite = values.filter(\.isFinite) + (includeZero ? [0] : [])
            let minimum = finite.min() ?? 0
            let maximum = finite.max() ?? 1
            let magnitude = max(abs(minimum), abs(maximum))
            scale = magnitude > 0 ? magnitude : 1
            let low = minimum / scale
            let high = maximum / scale
            let padding = high > low ? (high - low) * 0.08 : 0.1
            let limit = min(Double.greatestFiniteMagnitude / scale, 2)
            if magnitude == 0 {
                lower = includeZero ? 0 : -1
                upper = 1
            } else {
                lower = includeZero && minimum >= 0 ? 0 : max(-limit, low - padding)
                upper = min(limit, high + padding)
            }
        }

        func fraction(_ value: Double) -> CGFloat {
            let result = (value / scale - lower) / (upper - lower)
            return CGFloat(min(1, max(0, result.isFinite ? result : 0.5)))
        }

        func value(at fraction: Double) -> Double {
            let normalized = lower * (1 - fraction) + upper * fraction
            let result = normalized * scale
            return result.isFinite ? result : (normalized < 0 ? -Double.greatestFiniteMagnitude : Double.greatestFiniteMagnitude)
        }
    }
}
