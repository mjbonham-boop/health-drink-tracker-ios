import Foundation

/// Measurement definitions are source-specific. Apple's SDNN and Oura's overnight
/// HRV are intentionally separate and must never be pooled or substituted.
public enum Metric: String, Codable, CaseIterable, Identifiable, Sendable {
    case sleepMinutes, awakeMinutes, deepMinutes, remMinutes
    case hrvSDNN, restingHeartRate, exerciseMinutes, respiratoryRate
    case sleepQuality, energy, mood, anxiety
    case appleSleepScore, ouraSleepScore, ouraReadiness
    case ouraHRV, ouraRestingHeartRate, ouraAwakeMinutes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sleepMinutes: return "Apple sleep duration"
        case .awakeMinutes: return "Apple time awake"
        case .deepMinutes: return "Apple deep sleep"
        case .remMinutes: return "Apple REM sleep"
        case .hrvSDNN: return "Apple daily HRV (SDNN)"
        case .restingHeartRate: return "Apple daily resting heart rate"
        case .exerciseMinutes: return "Apple daily exercise"
        case .respiratoryRate: return "Apple daily breathing rate"
        case .sleepQuality: return "Sleep quality"
        case .energy: return "Energy"
        case .mood: return "Mood"
        case .anxiety: return "Anxiety"
        case .appleSleepScore: return "Apple sleep score"
        case .ouraSleepScore: return "Oura sleep score"
        case .ouraReadiness: return "Oura Readiness score"
        case .ouraHRV: return "Oura overnight HRV"
        case .ouraRestingHeartRate: return "Oura overnight resting heart rate"
        case .ouraAwakeMinutes: return "Oura time awake"
        }
    }

    public var unit: String {
        switch self {
        case .sleepMinutes, .awakeMinutes, .deepMinutes, .remMinutes,
             .exerciseMinutes, .ouraAwakeMinutes: return "min"
        case .hrvSDNN, .ouraHRV: return "ms"
        case .restingHeartRate, .ouraRestingHeartRate: return "bpm"
        case .respiratoryRate: return "breaths/min"
        case .sleepQuality, .energy, .mood, .anxiety: return "/5"
        case .appleSleepScore, .ouraSleepScore, .ouraReadiness: return "/100"
        }
    }

    public var isManual: Bool {
        switch self {
        case .sleepQuality, .energy, .mood, .anxiety, .appleSleepScore,
             .ouraSleepScore, .ouraReadiness, .ouraHRV, .ouraRestingHeartRate:
            return true
        default:
            return false
        }
    }
}
