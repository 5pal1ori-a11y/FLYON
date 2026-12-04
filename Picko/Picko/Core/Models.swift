import Foundation

/// 서버가 금액을 문자열("59000.00") 또는 숫자로 내려줘도 읽을 수 있는 금액 타입
struct Money: Codable, Hashable {
    let value: Decimal

    init(_ value: Decimal) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self), let decimal = Decimal(string: string) {
            value = decimal
        } else if let double = try? container.decode(Double.self) {
            value = Decimal(double)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "금액 형식이 아니에요")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode("\(value)")
    }
}

struct User: Codable, Hashable {
    let id: Int
    let email: String?
    var displayName: String?
    let tier: String
    let isAdmin: Bool
    let hasApple: Bool
}

struct TokenResponse: Codable {
    let accessToken: String
    let refreshToken: String
    let user: User
}

struct Preferences: Codable, Equatable {
    var budgetMin: Money?
    var budgetMax: Money?
    var preferredBrands: [String]
    var excludedBrands: [String]
    var priorities: [String]
    var personalizationEnabled: Bool
    var saveHistoryEnabled: Bool
}

struct CompareAttribute: Codable, Hashable {
    let key: String
    let label: String
}

struct Category: Codable, Identifiable, Hashable {
    let id: Int
    let parentId: Int?
    let slug: String
    let name: String
    let icon: String?
    let searchKeyword: String?
    let children: [Category]
}

struct Offer: Codable, Identifiable, Hashable {
    let id: Int
    let productId: Int
    let providerCode: String
    let providerName: String
    let sellerName: String?
    let title: String
    let price: Money?
    let discountPrice: Money?
    let effectivePrice: Money?
    let shippingFee: Money?
    let imageUrl: String?
    let availabilityStatus: String
    let dataUpdatedAt: Date
    let isAffiliate: Bool
    let attribution: String
    let priceTrackingSupported: Bool
    let isMock: Bool

    var displaySeller: String { sellerName ?? providerName }
}

struct Product: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let brand: String?
    let modelNumber: String?
    let categoryId: Int?
    let sourceCategory: String?
    let imageUrl: String?
    let lowestPrice: Money?
    let highestPrice: Money?
    let offerCount: Int
    let bestOfferId: Int?
    let priceUpdatedAt: Date?
    let priceTrackingSupported: Bool
    let isMock: Bool
    let offers: [Offer]

    var imageURL: URL? { imageUrl.flatMap(URL.init(string:)) }
    var bestOffer: Offer? { offers.first { $0.id == bestOfferId } ?? offers.first }
    var isAffiliate: Bool { offers.contains { $0.isAffiliate } }
}

struct ProviderStatus: Codable, Hashable {
    let code: String
    let name: String
    let status: String
    let message: String?
    let attribution: String?
    let isAffiliate: Bool?
}

struct FilterProvider: Codable, Hashable {
    let code: String
    let name: String
}

struct AvailableFilters: Codable {
    let brands: [String]?
    let providers: [FilterProvider]?
    let freeShipping: Bool?
}

struct SearchResponse: Codable {
    let query: String
    let total: Int
    let products: [Product]
    let providers: [ProviderStatus]
    let dataStatus: String
    let notice: String?
    let availableFilters: AvailableFilters?
}

// MARK: AI
struct AIIntent: Codable, Hashable {
    let searchKeyword: String?
    let budgetMin: Int?
    let budgetMax: Int?
}

struct AIUsage: Codable, Hashable {
    let limit: Int
    let used: Int
    let remaining: Int
}

struct Recommendation: Codable, Identifiable, Hashable {
    let product: Product
    let score: Double
    let breakdown: [String: Double?]
    let overBudget: Bool
    let reason: String
    let pros: [String]
    let cons: [String]
    let bestFor: String?
    let analysisSource: String

    var id: Int { product.id }
}

struct AgentResult: Codable, Hashable {
    let message: String
    let mode: String?
    let understanding: String?
    let conditions: [String]?
    let clarifyingQuestion: String?
    let products: [Recommendation]
    let providers: [ProviderStatus]?
    let dataStatus: String?
    let notices: [String]?
    let suggestions: [String]?
    let usage: AIUsage?
    let recognized: Bool?
    let matchCertainty: String?
    let intent: AIIntent?
}

struct ChatMessage: Codable, Identifiable, Hashable {
    let id: Int
    let role: String
    let content: String
    let payload: AgentResult?
    let createdAt: Date

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        role = try c.decode(String.self, forKey: .role)
        content = try c.decode(String.self, forKey: .content)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        // 사용자 메시지의 payload 는 {"source": …} 형태라 AgentResult 로 읽히지 않는다 → nil
        payload = role == "assistant" ? (try? c.decode(AgentResult.self, forKey: .payload)) : nil
    }
}

struct Conversation: Codable, Identifiable, Hashable {
    let id: Int
    let title: String?
    let updatedAt: Date
    let messages: [ChatMessage]?
}

struct MessagesResponse: Codable {
    let messages: [ChatMessage]
}

// MARK: 비교 · 관심 · 알림
struct ComparisonRow: Codable, Identifiable, Hashable {
    let key: String
    let label: String
    let values: [String?]
    var id: String { key }
}

struct ComparisonItemAnalysis: Codable, Hashable {
    let productId: Int
    let pros: [String]
    let cons: [String]
    let bestFor: String?
}

struct ComparisonAnalysis: Codable, Hashable {
    let cheapestProductId: Int?
    let items: [ComparisonItemAnalysis]
    let notes: [String]
}

struct Comparison: Codable, Identifiable, Hashable {
    let id: Int
    let products: [Product]
    let rows: [ComparisonRow]
    let analysis: ComparisonAnalysis
}

struct PriceAlert: Codable, Identifiable, Hashable {
    let id: Int
    let productId: Int
    let targetPrice: Money
    let isActive: Bool
    let status: String   // watching | triggered | unsupported
    let lastPrice: Money?
    let lastCheckedAt: Date?
    let triggeredAt: Date?
}

struct WishlistItem: Codable, Identifiable, Hashable {
    let id: Int
    let createdAt: Date
    let priceWhenAdded: Money?
    let priceChange: Money?
    let product: Product
    let alert: PriceAlert?
}

struct PricePoint: Codable, Identifiable, Hashable {
    let recordedAt: Date
    let price: Money
    var id: Date { recordedAt }
}

struct ClickResponse: Codable {
    let url: String
    let isAffiliate: Bool
    let disclosure: String?
}

struct SearchHistoryItem: Codable, Identifiable, Hashable {
    let id: Int
    let query: String
    let kind: String
    let resultCount: Int
    let createdAt: Date
}

struct Plan: Codable, Identifiable, Hashable {
    let code: String
    let name: String
    let priceKrw: Int
    let dailyAiSearches: Int
    let maxWishlist: Int
    let priceAlertsEnabled: Bool
    let features: [String]
    let appleProductId: String?
    var id: String { code }
}

struct LegalConfig: Codable, Hashable {
    let privacyUrl: String
    let termsUrl: String
    let supportEmail: String
}

struct ConfigProvider: Codable, Hashable {
    let code: String
    let name: String
    let isAffiliate: Bool
}

struct ServerConfig: Codable, Hashable {
    let brandName: String
    let legal: LegalConfig
    let billingEnforced: Bool
    let productData: String   // connected | pending
    let ai: String            // llm | rules
    let hasSampleData: Bool
    let providers: [ConfigProvider]
}

struct UsageInfo: Codable, Hashable {
    let limit: Int
    let used: Int
    let remaining: Int
    let llmEnabled: Bool
}

struct EmptyResponse: Codable {}

// MARK: - 장바구니 캡처 분석 · 쿠폰

struct CartItem: Codable, Hashable {
    let name: String
    let price: Int?
    let quantity: Int
}

struct CartParseResponse: Codable {
    let items: [CartItem]
    let notice: String?
}

struct CartMatchRequest: Encodable {
    let name: String
    let price: Int?
    let quantity: Int
}

struct CartCandidate: Codable, Identifiable, Hashable {
    let product: Product
    let offerId: Int
    let sellerName: String?
    let title: String
    let price: Money
    let shippingFee: Money?
    let couponId: Int?
    let couponName: String?
    let couponDiscount: Money
    let finalPrice: Money
    let certainty: String
    let caution: String?

    var id: Int { offerId }
}

struct CartMatchResponse: Codable, Hashable {
    let status: String
    let query: String
    let candidates: [CartCandidate]
    let bestOfferId: Int?
    let saving: Money?
    let notice: String?
}

struct Coupon: Codable, Identifiable, Hashable {
    let id: Int
    let mall: String
    let name: String
    let kind: String
    let value: Money
    let minOrder: Money?
    let maxDiscount: Money?
    let expiresOn: String?
    let expired: Bool
}

struct CouponDraft: Codable {
    let recognized: Bool
    let mall: String?
    let name: String?
    let kind: String?
    let value: Money?
    let minOrder: Money?
    let maxDiscount: Money?
    let expiresOn: String?
}

struct CouponRequest: Encodable {
    let mall: String?
    let name: String
    let kind: String
    let value: Int
    let minOrder: Int?
    let maxDiscount: Int?
    let expiresOn: String?
}

struct TextBody: Encodable {
    let text: String
}

struct ExternalSearchSite: Codable, Hashable, Identifiable {
    let name: String
    let url: String

    var id: String { name }
}

struct ExternalSearchResponse: Codable {
    let query: String
    let sites: [ExternalSearchSite]
    let notice: String?
}
