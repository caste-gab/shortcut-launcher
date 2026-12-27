import Foundation

/// How the Mac is now.
public enum MacStatus: Equatable, Sendable {
    /// `left` is until it is empty, or full. Nil while macOS is still working it out.
    public enum Power: Equatable, Sendable {
        case battery(left: TimeInterval?)
        case charging(left: TimeInterval?)
        case plugged
    }

    case battery(level: Int, power: Power)
    case disk(name: String, free: Int64, total: Int64)
    case address(String, network: String)

    public var title: String {
        switch self {
        case .battery(let level, _): "\(tr("Batteria")) \(level)%"
        case .disk(_, let free, _): tr("\(Self.written(free)) liberi")
        case .address(let address, _): address
        }
    }

    public var detail: String? {
        switch self {
        case .battery(_, .battery(let left)): left.map { tr("Restano circa \(TimerRequest.written($0))") }
        case .battery(_, .charging(let left)):
            left.map { tr("In carica, piena tra circa \(TimerRequest.written($0))") } ?? tr("In carica")
        case .battery(let level, .plugged): level >= 100 ? tr("Carica") : tr("Collegata alla corrente")
        case .disk(let name, _, let total): tr("\(name), \(Self.written(total)) in tutto")
        case .address(_, let network): tr("Indirizzo IP · \(network)")
        }
    }

    /// As the Finder writes it.
    private static func written(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}
