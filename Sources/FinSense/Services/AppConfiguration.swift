// Sources/FinSense/Services/AppConfiguration.swift
import Foundation

public struct AppConfiguration {
    public static let shared = AppConfiguration()

    public let apiBaseURL: String
    public let appEnvironment: String
    public let isVerboseLoggingEnabled: Bool

    public init() {
        let env = ProcessInfo.processInfo.environment

        #if DEBUG
        let fallbackBaseURL = "http://localhost:8080/api/v1"
        let fallbackEnv = "development"
        let fallbackVerbose = true
        #else
        let fallbackBaseURL = "https://finsense-api-68268934875.us-central1.run.app/api/v1"
        let fallbackEnv = "production"
        let fallbackVerbose = false
        #endif

        if let customBaseURL = env["API_BASE_URL"], !customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.apiBaseURL = customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            self.apiBaseURL = fallbackBaseURL
        }

        if let customEnv = env["APP_ENVIRONMENT"], !customEnv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.appEnvironment = customEnv.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            self.appEnvironment = fallbackEnv
        }

        if let verboseFlag = env["ENABLE_VERBOSE_LOGGING"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !verboseFlag.isEmpty {
            self.isVerboseLoggingEnabled = (verboseFlag == "true" || verboseFlag == "1")
        } else {
            self.isVerboseLoggingEnabled = fallbackVerbose
        }
    }
}
