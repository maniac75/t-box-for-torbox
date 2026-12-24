import Foundation

/// Una suscripción de la cuenta (user/subscriptions). TorBox pide mostrar solo plan, medio de pago y estado.
struct Subscription: Decodable, Identifiable, Equatable {
    let planName: String
    let gateway: String
    let status: String
    let createdAt: String?
    var id: String { planName + gateway + (createdAt ?? "") }
    var isActive: Bool { status.lowercased() == "active" }

    enum CodingKeys: String, CodingKey { case plan_name, gateway, status, created_at }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        planName = c.flexString(.plan_name) ?? "—"
        gateway = c.flexString(.gateway) ?? ""
        status = c.flexString(.status) ?? ""
        createdAt = c.flexString(.created_at)
    }
}

/// Un pago de la cuenta (user/transactions).
struct Payment: Decodable, Identifiable, Equatable {
    let at: String?
    let type: String
    let amount: Double
    let transactionID: String
    var id: String { transactionID.isEmpty ? (at ?? "") + type : transactionID }

    enum CodingKeys: String, CodingKey { case at, type, amount, transaction_id }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        at = c.flexString(.at)
        type = c.flexString(.type) ?? ""
        amount = c.flexDouble(.amount) ?? 0
        transactionID = c.flexString(.transaction_id) ?? ""
    }
}

enum Billing {
    /// "patreon" → "Patreon". El medio "torbox" es la propia TorBox (por ejemplo, la prueba gratis).
    static func gatewayName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "": return "—"
        case "torbox": return "TorBox"
        case "paypal": return "PayPal"
        default: return raw.prefix(1).uppercased() + raw.dropFirst()
        }
    }

    /// Los pagos más nuevos primero.
    static func sorted(_ list: [Payment]) -> [Payment] {
        list.sorted { ($0.at ?? "") > ($1.at ?? "") }
    }
}

extension TorBoxAPI {
    func subscriptions() async throws -> [Subscription] {
        let data = try await sendRequest("user/subscriptions")
        return try decodeEnvelope([Subscription].self, from: data) ?? []
    }

    func payments() async throws -> [Payment] {
        let data = try await sendRequest("user/transactions")
        return Billing.sorted(try decodeEnvelope([Payment].self, from: data) ?? [])
    }
}
