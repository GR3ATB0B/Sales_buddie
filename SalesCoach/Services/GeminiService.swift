import Foundation

/// Sends a finished transcript to Google's Gemini Flash model and returns two
/// outputs: private pitch coaching, and a CRM-ready summary for SalesRabbit.
///
/// The CRM note is assembled *in code* from a structured set of fields the model
/// returns (see `CRMFields` / `analysisSchema`), so the pasted note has the exact
/// same shape every time regardless of how chatty the model is on a given call.
///
/// The API key lives in the Keychain (`KeychainService`), never in code.
final class GeminiService {

    /// Gemini Flash model id. Pinned to a dated release for stable behavior;
    /// bump this deliberately rather than tracking `-latest`.
    static let model = "gemini-2.5-flash"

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
        case network(URLError)
        case http(status: Int, body: String)
        case invalidResponse
        case blockedOrEmpty(String)

        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                return "No Gemini API key set. Add one in Settings."
            case .requestEncodingFailed:
                return "Couldn't build the request to Gemini."
            case .network(let e):
                return "Couldn't reach Gemini (\(e.localizedDescription)). Check your connection."
            case .http(let status, let body):
                return "Gemini returned HTTP \(status). \(body)"
            case .invalidResponse:
                return "Gemini returned an unexpected response shape."
            case .blockedOrEmpty(let reason):
                return "Gemini didn't return usable output (\(reason))."
            }
        }

        /// Whether re-running the same request later could plausibly succeed
        /// (transient connectivity / server issues) vs. a hard failure.
        var isRetryable: Bool {
            switch self {
            case .network:
                return true
            case .http(let status, _):
                return status == -1 || (500...599).contains(status) || status == 429
            case .missingAPIKey, .requestEncodingFailed, .invalidResponse, .blockedOrEmpty:
                return false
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
        } catch let urlError as URLError {
            throw GeminiError.network(urlError)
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

        let addressLine = (address?.isEmpty == false)
            ? "Known address / label for this door: \(address!)\n\n"
            : ""

        // FABLE tuning lives here. The CRM note is assembled deterministically in
        // `CRMFields.formattedNote` from the structured fields below, so we only
        // steer *content* here, not layout.
        let userText = """
        You are an elite door-to-door sales coach and CRM assistant. You are given \
        the raw, on-device transcript of a single doorstep conversation between a \
        sales rep ("the rep") and a prospect. The transcript may be noisy or have \
        missing words — infer sensibly, never invent facts that aren't supported.

        Return two things.

        (1) coaching — candid, specific feedback written directly to the rep, for \
        their eyes only. 3–6 short bullet-style sentences. Prioritize what will win \
        the next door: talk/listen ratio, whether they uncovered the real objection, \
        pacing and interrupts, missed close/assumptive-close moments, rapport, and \
        one concrete thing to try next time. Be direct and useful, not flattering. \
        If the pitch went well, say what specifically worked so they repeat it.

        (2) crm — structured facts for the CRM. Fill every field. For any field the \
        conversation doesn't establish, return an empty string "" (do NOT guess). \
        Keep values short and factual — no coaching opinions here.
          • prospectName: the prospect's name if stated, else "".
          • disposition: the outcome, in SalesRabbit style. Use one of exactly: \
        "Sold", "Appointment Set", "Callback", "Interested", "Not Interested", \
        "Not Home", "Do Not Contact". Pick the closest.
          • interestLevel: "High", "Medium", or "Low".
          • objection: the prospect's main objection or concern in a few words \
        (e.g. "Happy with current provider", "Price", "Renting"), else "".
          • nextStep: the concrete agreed next action (e.g. "Callback Tue 6pm", \
        "Sending quote by text", "Come back when spouse is home"), else "".
          • followUpDate: any date/time to follow up, as stated (e.g. "Tue 6pm", \
        "next week"), else "".
          • notes: one short line of extra context worth keeping (household \
        details, competitor named, etc.), else "".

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
                temperature: 0.4,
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
              let payload = try? JSONDecoder().decode(AnalysisPayload.self, from: inner) else {
            throw GeminiError.invalidResponse
        }

        let coaching = payload.coaching.trimmingCharacters(in: .whitespacesAndNewlines)
        return Analysis(
            coaching: coaching.isEmpty ? "No coaching was returned for this session." : coaching,
            crmSummary: payload.crm.formattedNote
        )
    }
}

// MARK: - Structured CRM fields → deterministic note

/// The structured CRM fields the model fills. Kept separate from the pasted note
/// so the note's format is fixed in code (`formattedNote`) and identical every run.
private struct CRMFields: Decodable {
    var prospectName: String = ""
    var disposition: String = ""
    var interestLevel: String = ""
    var objection: String = ""
    var nextStep: String = ""
    var followUpDate: String = ""
    var notes: String = ""

    private enum CodingKeys: String, CodingKey {
        case prospectName, disposition, interestLevel, objection, nextStep, followUpDate, notes
    }

    // Decode defensively so a model response that omits an "empty" field (or
    // sends null) still yields a valid note instead of failing the whole parse.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys) -> String {
            (try? c.decode(String.self, forKey: key)) ?? ""
        }
        prospectName = string(.prospectName)
        disposition = string(.disposition)
        interestLevel = string(.interestLevel)
        objection = string(.objection)
        nextStep = string(.nextStep)
        followUpDate = string(.followUpDate)
        notes = string(.notes)
    }

    /// Renders the SalesRabbit-ready note. Always emits the core lines in the
    /// same order; optional lines (follow-up, notes) appear only when present.
    var formattedNote: String {
        func value(_ s: String, fallback: String = "—") -> String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? fallback : t
        }

        var lines: [String] = [
            "Disposition: \(value(disposition))",
            "Interest: \(value(interestLevel))",
            "Prospect: \(value(prospectName))",
            "Objection: \(value(objection, fallback: "None noted"))",
            "Next step: \(value(nextStep, fallback: "None set"))",
        ]

        let followUp = followUpDate.trimmingCharacters(in: .whitespacesAndNewlines)
        if !followUp.isEmpty { lines.append("Follow-up: \(followUp)") }

        let extra = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty { lines.append("Notes: \(extra)") }

        return lines.joined(separator: "\n")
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
        let temperature: Double
        let responseMimeType: String
        let responseSchema: Schema
    }
    /// Minimal subset of the OpenAPI-style schema Gemini accepts for structured output.
    struct Schema: Encodable {
        let type: String
        var properties: [String: Schema]?
        var required: [String]?

        // Gemini's responseSchema uses the OpenAPI Type enum (uppercase).
        private static let stringSchema = Schema(type: "STRING")

        private static let crmSchema = Schema(
            type: "OBJECT",
            properties: [
                "prospectName": stringSchema,
                "disposition": stringSchema,
                "interestLevel": stringSchema,
                "objection": stringSchema,
                "nextStep": stringSchema,
                "followUpDate": stringSchema,
                "notes": stringSchema,
            ],
            required: [
                "prospectName", "disposition", "interestLevel",
                "objection", "nextStep", "followUpDate", "notes",
            ]
        )

        static let analysisSchema = Schema(
            type: "OBJECT",
            properties: [
                "coaching": stringSchema,
                "crm": crmSchema,
            ],
            required: ["coaching", "crm"]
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
    let crm: CRMFields
}
