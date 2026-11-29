// Sources/FinSense/Services/BackendAPIClient.swift
import Foundation
import zlib

public final class BackendAPIClient {
    public static let shared = BackendAPIClient()
    private let session: URLSession
    private let stateLock = NSLock()
    private var lastSuccessfulContactAt: Date = .distantPast

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60.0
        config.timeoutIntervalForResource = 180.0
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 4
        self.session = URLSession(configuration: config)
    }

    private func markSuccessfulContact() {
        stateLock.lock()
        lastSuccessfulContactAt = Date()
        stateLock.unlock()
    }

    private func shouldWarmUp(baseURL: String) -> Bool {
        if baseURL.contains("localhost") || baseURL.contains("127.0.0.1") {
            return false
        }
        stateLock.lock()
        let elapsed = Date().timeIntervalSince(lastSuccessfulContactAt)
        stateLock.unlock()
        return elapsed > 240.0
    }

    /// Lightweight cold-start wake-up ping for serverless backends (e.g. Cloud Run) before heavy uploads.
    public func warmUpIfNeeded(baseURL: String) async {
        guard shouldWarmUp(baseURL: baseURL),
              let url = URL(string: "\(baseURL)/health") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 20.0
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let (_, httpRes) = try? await executeDataWithRetry(for: req, maxRetries: 1),
           (200...299).contains(httpRes.statusCode) {
            markSuccessfulContact()
        }
    }

    // MARK: - Autenticação
    public func login(baseURL: String, email: String, password: String) async throws -> AuthResponse {
        await warmUpIfNeeded(baseURL: baseURL)
        guard let url = URL(string: "\(baseURL)/auth/login") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])

        return try await sendRequest(req, maxRetries: 2)
    }

    public func register(baseURL: String, fullName: String, email: String, password: String) async throws -> AuthResponse {
        await warmUpIfNeeded(baseURL: baseURL)
        guard let url = URL(string: "\(baseURL)/auth/register") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "full_name": fullName,
            "email": email,
            "password": password
        ])

        return try await sendRequest(req, maxRetries: 2)
    }

    public func refreshTokens(baseURL: String, refreshToken: String) async throws -> AuthResponse {
        guard let url = URL(string: "\(baseURL)/auth/refresh") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])

        return try await sendRequest(req, maxRetries: 2)
    }

    // MARK: - Core Two-Way Sync
    public func pushPull(baseURL: String, requestPayload: SyncPushPullRequest) async throws -> SyncPushPullResponse {
        await warmUpIfNeeded(baseURL: baseURL)
        guard let url = URL(string: "\(baseURL)/sync/push-pull") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")

        if let token = await AuthService.shared.accessToken {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let rawBody = try encoder.encode(requestPayload)
        if rawBody.count > 2048, let compressed = Self.gzipCompress(rawBody), compressed.count < rawBody.count {
            req.httpBody = compressed
            req.setValue("gzip", forHTTPHeaderField: "Content-Encoding")
        } else {
            req.httpBody = rawBody
        }

        do {
            return try await sendRequest(req, maxRetries: 3)
        } catch let error as URLError where error.code == .userAuthenticationRequired {
            // Tentativa de renovação transparente
            let renewed = await AuthService.shared.renewTokens(baseURL: baseURL)
            if renewed, let newToken = await AuthService.shared.accessToken {
                req.setValue("Bearer \(newToken)", forHTTPHeaderField: "Authorization")
                return try await sendRequest(req, maxRetries: 2)
            } else {
                throw error
            }
        }
    }

    // MARK: - Lightweight Cloud Status Check
    public func fetchSyncStatus(
        baseURL: String,
        clientId: String,
        sinceRevision: Int64,
        ifNoneMatch: String? = nil
    ) async throws -> CloudSyncStatusCheckResult {
        var components = URLComponents(string: "\(baseURL)/sync/status")
        components?.queryItems = [
            URLQueryItem(name: "since_revision", value: String(max(0, sinceRevision))),
            URLQueryItem(name: "client_id", value: clientId)
        ]
        guard let url = components?.url else { throw URLError(.badURL) }

        func perform(_ token: String?) async throws -> (Data, HTTPURLResponse) {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 18.0
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
            if let ifNoneMatch, !ifNoneMatch.isEmpty {
                req.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match")
            }
            if let token {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            return try await executeDataWithRetry(for: req, maxRetries: 1)
        }

        let initialToken = await AuthService.shared.accessToken
        var (data, httpRes) = try await perform(initialToken)
        if httpRes.statusCode == 401 {
            let renewed = await AuthService.shared.renewTokens(baseURL: baseURL)
            if renewed, let newToken = await AuthService.shared.accessToken {
                (data, httpRes) = try await perform(newToken)
            } else {
                throw URLError(.userAuthenticationRequired)
            }
        }

        let responseETag = httpRes.value(forHTTPHeaderField: "ETag") ?? ifNoneMatch
        if httpRes.statusCode == 304 {
            markSuccessfulContact()
            return CloudSyncStatusCheckResult(status: nil, etag: responseETag, notModified: true)
        }
        guard (200...299).contains(httpRes.statusCode) else {
            throw URLError(httpRes.statusCode == 401 ? .userAuthenticationRequired : .badServerResponse)
        }

        markSuccessfulContact()
        let decoded = try JSONDecoder().decode(CloudSyncStatusResponseDTO.self, from: data)
        return CloudSyncStatusCheckResult(status: decoded, etag: responseETag, notModified: false)
    }

    // MARK: - Reset Cloud Data
    public func resetCloudData(baseURL: String, targets: [String]? = nil) async throws {
        guard let url = URL(string: "\(baseURL)/sync/reset") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        if let token = await AuthService.shared.accessToken {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let targets = targets, !targets.isEmpty {
            req.httpBody = try JSONSerialization.data(withJSONObject: ["targets": targets])
        }

        struct ResetResponse: Decodable {
            let message: String?
        }

        do {
            let _: ResetResponse = try await sendRequest(req)
        } catch let error as URLError where error.code == .userAuthenticationRequired {
            let renewed = await AuthService.shared.renewTokens(baseURL: baseURL)
            if renewed, let newToken = await AuthService.shared.accessToken {
                req.setValue("Bearer \(newToken)", forHTTPHeaderField: "Authorization")
                let _: ResetResponse = try await sendRequest(req)
            } else {
                throw error
            }
        }
    }

    public static func makeFlexibleDateDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let dateStr = try? container.decode(String.self) {
                let isoFormatter = ISO8601DateFormatter()
                isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let d = isoFormatter.date(from: dateStr) { return d }
                isoFormatter.formatOptions = [.withInternetDateTime]
                if let d = isoFormatter.date(from: dateStr) { return d }

                let df = DateFormatter()
                df.locale = Locale(identifier: "en_US_POSIX")
                for fmt in [
                    "yyyy-MM-dd'T'HH:mm:ss.SSSSSSZZZZZ",
                    "yyyy-MM-dd'T'HH:mm:ss.SSSSSSZ",
                    "yyyy-MM-dd'T'HH:mm:ssZZZZZ",
                    "yyyy-MM-dd'T'HH:mm:ssZ",
                    "yyyy-MM-dd HH:mm:ss",
                    "yyyy-MM-dd"
                ] {
                    df.dateFormat = fmt
                    if let d = df.date(from: dateStr) { return d }
                }
            } else if let num = try? container.decode(Double.self) {
                if num > 1e11 {
                    return Date(timeIntervalSince1970: num / 1000.0)
                } else if num > 1e9 {
                    return Date(timeIntervalSince1970: num)
                } else {
                    return Date(timeIntervalSinceReferenceDate: num)
                }
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Formato de data inválido para sincronização")
        }
        return decoder
    }

    private func sendRequest<T: Decodable>(_ req: URLRequest, maxRetries: Int = 2) async throws -> T {
        let (data, httpRes) = try await executeDataWithRetry(for: req, maxRetries: maxRetries)

        if httpRes.statusCode == 401 {
            throw URLError(.userAuthenticationRequired)
        }

        guard (200...299).contains(httpRes.statusCode) else {
            if let apiErr = try? JSONDecoder().decode(APIErrorResponse.self, from: data) {
                throw NSError(domain: "FinSenseAPI", code: httpRes.statusCode, userInfo: [NSLocalizedDescriptionKey: apiErr.error.message])
            }
            if let str = String(data: data, encoding: .utf8), !str.isEmpty {
                throw NSError(domain: "FinSenseAPI", code: httpRes.statusCode, userInfo: [NSLocalizedDescriptionKey: str])
            }
            throw URLError(.init(rawValue: httpRes.statusCode))
        }

        markSuccessfulContact()
        let decoder = Self.makeFlexibleDateDecoder()
        return try decoder.decode(T.self, from: data)
    }

    private func executeDataWithRetry(for request: URLRequest, maxRetries: Int) async throws -> (Data, HTTPURLResponse) {
        let isRunningTests = NSClassFromString("XCTestCase") != nil
        let effectiveRetries = isRunningTests ? min(maxRetries, 1) : maxRetries
        var lastError: Error = URLError(.unknown)

        for attempt in 0...effectiveRetries {
            if attempt > 0 {
                let baseDelay: Double = isRunningTests ? 0.05 : pow(2.0, Double(attempt - 1)) * 1.0
                let jitter: Double = isRunningTests ? 0.0 : Double.random(in: 0.0...0.4)
                try await Task.sleep(nanoseconds: UInt64((baseDelay + jitter) * 1_000_000_000))
            }

            do {
                let (data, response) = try await session.data(for: request)
                guard let httpRes = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }
                if Self.isTransientHTTPStatus(httpRes.statusCode), attempt < effectiveRetries {
                    lastError = URLError(.badServerResponse)
                    continue
                }
                return (data, httpRes)
            } catch let urlErr as URLError where Self.isTransientURLError(urlErr.code) && attempt < effectiveRetries {
                lastError = urlErr
                continue
            } catch {
                throw error
            }
        }
        throw lastError
    }

    private static func isTransientHTTPStatus(_ code: Int) -> Bool {
        code == 408 || code == 429 || code == 500 || code == 502 || code == 503 || code == 504
    }

    private static func isTransientURLError(_ code: URLError.Code) -> Bool {
        switch code {
        case .timedOut, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet:
            return true
        default:
            return false
        }
    }

    public static func gzipCompress(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        var stream = z_stream()
        let initStatus = deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, MAX_WBITS + 16, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else { return nil }
        defer { deflateEnd(&stream) }

        var output = Data(capacity: data.count / 2)
        let chunkSize = 16384
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        return data.withUnsafeBytes { rawPtr -> Data? in
            guard let baseAddr = rawPtr.bindMemory(to: Bytef.self).baseAddress else { return nil }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: baseAddr)
            stream.avail_in = uInt(data.count)

            repeat {
                let status: Int32 = buffer.withUnsafeMutableBufferPointer { bufPtr in
                    stream.next_out = bufPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return deflate(&stream, Z_FINISH)
                }
                if status == Z_STREAM_ERROR { return nil }
                let have = chunkSize - Int(stream.avail_out)
                if have > 0 {
                    output.append(buffer, count: have)
                }
            } while stream.avail_out == 0

            return output
        }
    }
}
