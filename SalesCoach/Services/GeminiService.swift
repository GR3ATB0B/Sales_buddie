import Foundation

/// Sends a finished transcript to Google's Gemini Flash model and returns two
/// outputs: private pitch coaching, and a CRM-ready summary for SalesRabbit.
///
/// This is the framework stub. The prompt wording and the exact CRM-summary
/// template are intentionally minimal — FABLE owns tuning those once the
/// SalesRabbit notes format is confirmed (see the open question in the spec).
///
/// The API key lives in the Keychain (`KeychainService`), never in code.
final class GeminiService {

    /// Gemini Flash model id. `gemini-flash-latest` tracks the current Flash
    /// release; pin to a dated id (e.g. `gemini-2.5-flash`) if you need stability.
    static let model = "gemini-flash-latest"

    private let session: URLSession
    private let apiKeyProvider: () -> String?

    /// - Parameter apiKeyProvider: returns the current API key. Defaults to the
    ///   Keychain so the key is read fresh on every call.
    init(
        session: URLSession = .shared,
        apiKeyProvider: @escaping () -> String? = { KeychainService.loadAPIKey() }
    ) {
        self.session = session
        self.apiKeyProvider = apiKeyProvider
    }

    enum GeminiError: LocalizedError {
        case missingAPIKey
        case requestEncodingFailed
        case http(status: Int, body: String)
        case invalidResponse
        case blockedOrEmpty(String)

        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                return "No Gemini API key set. Add one in Settings."
            case .requestEncodingFailed:
                return "Couldn't build the request to Gemini."
            case .http(let status, let body):
                return "Gemini returned HTTP \(status). \(body)"
            case .invalidResponse:
                return "Gemini returned an unexpected response shape."
            case .blockedOrEmpty(let reason):
                return "Gemini didn't return usable output (\(reason))."
            }
        }
    }

    /// The two-part result the UI renders.
    struct Analysis: Equatable {
        let coaching: String
        let crmSummary: String
    }

    // MARK: - Public API

    /// Analyzes a transcript. `address` is optional context to sharpen the CRM note.
    func analyze(transcript: String, address: String? = nil) async throws -> Analysis {
        guard let apiKey = apiKeyProvider(), !apiKey.isEmpty else {
            throw GeminiError.missingAPIKey
        }

        let request = try buildRequest(apiKey: apiKey, transcript: transcript, address: address)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw GeminiError.http(status: -1, body: error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GeminiError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "<no body>"
            throw GeminiError.http(status: http.statusCode, body: body)
        }

        return try Self.parseAnalysis(from: data)
    }

    // MARK: - Request building

    private var endpointURL: URL {
        URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(Self.model):generateContent")!
    }

    private func buildRequest(apiKey: String, transcript: String, address: String?) throws -> URLRequest {
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Header auth keeps the key out of the URL / server logs.
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 60

        let addressLine = (address?.isEmpty == false) ? "Address / context: \(address!)\n\n" : ""

        // FABLE: prompt wording + CRM template live here. Refine once the
        // SalesRabbit notes format is confirmed. Structured JSON output
        // (responseSchema below) guarantees the two fields come back cleanly.
        let userText = """
        You are a door-to-door sales coach. Analyze the following recorded \
        conversation transcript and produce two things.

        1. "coaching": private, candid feedback for the rep only. Cover pacing, \
        objection handling, talk/listen ratio, moments they could have closed \
        harder, and what worked.

        2. "crmSummary": a concise, CRM-ready note to paste into SalesRabbit. \
        Include (when present) the prospect's name, address, main objection, \
        interest level, and the agreed next step. Keep it factual — no coaching \
        opinions in this field.

        \(addressLine)Transcript:
        \"\"\"
        \(transcript)
        \"\"\"
        """

        let body = GenerateContentRequest(
            contents: [
                .init(role: "user", parts: [.init(text: userText)])
            ],
            generationConfig: .init(
                responseMimeType: "application/json",
                responseSchema: .analysisSchema
            )
        )

        do {
            request.httpBody = try JSONEncoder().encode(body)
        } catch {
            throw GeminiError.requestEncodingFailed
        }
        return request
    }

    // MARK: - Response parsing

    private static func parseAnalysis(from data: Data) throws -> Analysis {
        let decoded = try JSONDecoder().decode(GenerateContentResponse.self, from: data)

        guard let candidate = decoded.candidates?.first else {
            let reason = decoded.promptFeedback?.blockReason ?? "no candidates"
            throw GeminiError.blockedOrEmpty(reason)
        }
        guard let text = candidate.content?.parts?.compactMap(\.text).joined(),
              !text.isEmpty else {
            throw GeminiError.blockedOrEmpty(candidate.finishReason ?? "empty content")
        }

        // The model was asked for JSON (responseMimeType). Decode the inner object.
        guard let inner = text.data(using: .utf8),
              let analysis = try? JSONDecoder().decode(AnalysisPayload.self, from: inner) else {
            throw GeminiError.invalidResponse
        }
        return Analysis(coaching: analysis.coaching, crmSummary: analysis.crmSummary)
    }
}

// MARK: - Wire types (Gemini generateContent)

private struct GenerateContentRequest: Encodable {
    struct Content: Encodable {
        let role: String
        let parts: [Part]
    }
    struct Part: Encodable {
        let text: String
    }
    struct GenerationConfig: Encodable {
        let responseMimeType: String
        let responseSchema: Schema
    }
    /// Minimal subset of the OpenAPI-style schema Gemini accepts for structured output.
    struct Schema: Encodable {
        let type: String
        var properties: [String: Schema]?
        var required: [String]?

        // Gemini's responseSchema uses the OpenAPI Type enum (uppercase).
        static let analysisSchema = Schema(
            type: "OBJECT",
            properties: [
                "coaching": Schema(type: "STRING"),
                "crmSummary": Schema(type: "STRING"),
            ],
            required: ["coaching", "crmSummary"]
        )

        init(type: String, properties: [String: Schema]? = nil, required: [String]? = nil) {
            self.type = type
            self.properties = properties
            self.required = required
        }
    }

    let contents: [Content]
    let generationConfig: GenerationConfig
}

private struct GenerateContentResponse: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable {
            struct Part: Decodable { let text: String? }
            let parts: [Part]?
        }
        let content: Content?
        let finishReason: String?
    }
    struct PromptFeedback: Decodable {
        let blockReason: String?
    }
    let candidates: [Candidate]?
    let promptFeedback: PromptFeedback?
}

/// The JSON object the model returns inside its text part.
private struct AnalysisPayload: Decodable {
    let coaching: String
    let crmSummary: String
}
