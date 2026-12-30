import Foundation

enum SeedVCError: LocalizedError {
    case invalidURL(String)
    case uploadFailed(String)
    case callFailed(String)
    case serverError(String)
    case noOutputAudio
    case downloadFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidURL(let s): return "رابط المساحة غير صالح: \(s)"
        case .uploadFailed(let m): return "فشل رفع الملف الصوتي إلى السيرفر: \(m)"
        case .callFailed(let m): return "فشل بدء معالجة الصوت على السيرفر: \(m)"
        case .serverError(let m): return "رد السيرفر بخطأ: \(m)"
        case .noOutputAudio: return "لم يُعد السيرفر ملفاً صوتياً في النتيجة"
        case .downloadFailed(let m): return "فشل تحميل الصوت الناتج: \(m)"
        case .cancelled: return "تم إلغاء العملية"
        }
    }
}

struct SpaceEndpointSchema {
    let apiPrefix: String       // "/gradio_api" (Gradio 5) or "" (Gradio 4)
    let endpointName: String    // e.g. "predict" or "predict_1"
    let parameters: [[String: Any]]
}

final class SeedVCClient {
    static let defaultSpaceURL = "https://plachta-seed-vc.hf.space"

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 600
        self.session = URLSession(configuration: config)
    }

    // MARK: - Normalize Space Base URL
    private func normalizedBaseURL(_ raw: String) throws -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = Self.defaultSpaceURL }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "https://" + s
        }
        // Convert huggingface.co/spaces/user/repo -> https://user-repo.hf.space
        if s.contains("huggingface.co/spaces/") {
            if let range = s.range(of: "huggingface.co/spaces/") {
                let tail = String(s[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let parts = tail.split(separator: "/")
                if parts.count >= 2 {
                    let owner = parts[0].lowercased().replacingOccurrences(of: "_", with: "-")
                    let repo = parts[1].lowercased().replacingOccurrences(of: "_", with: "-")
                    s = "https://\(owner)-\(repo).hf.space"
                }
            }
        }
        while s.hasSuffix("/") { s.removeLast() }
        guard URL(string: s) != nil else {
            throw SeedVCError.invalidURL(raw)
        }
        return s
    }

    private func authorizedRequest(url: URL, method: String = "GET", hfToken: String?) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Cutie-iOS/1.0", forHTTPHeaderField: "User-Agent")
        if let token = hfToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    // MARK: - Test Connection & Discover Gradio API Schema
    func discoverSchema(spaceURL rawURL: String, preferredEndpoint: String, hfToken: String?) async throws -> SpaceEndpointSchema {
        let base = try normalizedBaseURL(rawURL)
        let prefixes = ["/gradio_api", ""]

        for prefix in prefixes {
            guard let infoURL = URL(string: "\(base)\(prefix)/info") else { continue }
            LogManager.record(.network, category: "Seed-VC", "فحص واجهة المساحة: \(infoURL.absoluteString)")

            let req = authorizedRequest(url: infoURL, method: "GET", hfToken: hfToken)
            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse else { continue }
                LogManager.record(.network, category: "Seed-VC", "استجابة /info: HTTP \(http.statusCode)")

                if http.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let named = json["named_endpoints"] as? [String: Any] {

                    let cleanPref = preferredEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
                    let prefKey = cleanPref.hasPrefix("/") ? cleanPref : "/\(cleanPref)"

                    // 1. Try user-specified endpoint if present
                    if !cleanPref.isEmpty,
                       let epObj = named[prefKey] as? [String: Any],
                       let params = epObj["parameters"] as? [[String: Any]] {
                        let epName = String(prefKey.dropFirst())
                        LogManager.record(.success, category: "Seed-VC", "تم اكتشاف نقطة الاتصال: \(prefix)/call/\(epName) (\(params.count) معامل)")
                        return SpaceEndpointSchema(apiPrefix: prefix, endpointName: epName, parameters: params)
                    }

                    // 2. Auto-detect best Seed-VC voice conversion endpoint (looks for 2 audio inputs)
                    var bestMatch: (String, [[String: Any]], Int)? = nil
                    for (key, val) in named {
                        guard let epObj = val as? [String: Any],
                              let params = epObj["parameters"] as? [[String: Any]] else { continue }

                        let audioCount = params.filter { p in
                            let comp = (p["component"] as? String ?? "").lowercased()
                            let label = (p["label"] as? String ?? "").lowercased()
                            return comp.contains("audio") || label.contains("source") || label.contains("reference") || label.contains("target")
                        }.count

                        let hasDiffusion = params.contains { p in
                            let name = (p["parameter_name"] as? String ?? "").lowercased()
                            let label = (p["label"] as? String ?? "").lowercased()
                            return name.contains("diffusion") || label.contains("diffusion") || name.contains("steps")
                        }

                        var score = audioCount * 10 + (hasDiffusion ? 20 : 0)
                        if key == "/predict" { score += 5 }
                        if audioCount >= 2 {
                            if bestMatch == nil || score > bestMatch!.2 {
                                bestMatch = (String(key.dropFirst()), params, score)
                            }
                        }
                    }

                    if let match = bestMatch {
                        LogManager.record(.success, category: "Seed-VC", "اكتشاف تلقائي لنقطة الاتصال: \(prefix)/call/\(match.0) (\(match.1.count) معامل)")
                        return SpaceEndpointSchema(apiPrefix: prefix, endpointName: match.0, parameters: match.1)
                    }

                    // 3. Fallback to first named endpoint
                    if let first = named.first,
                       let epObj = first.value as? [String: Any],
                       let params = epObj["parameters"] as? [[String: Any]] {
                        let epName = first.key.hasPrefix("/") ? String(first.key.dropFirst()) : first.key
                        return SpaceEndpointSchema(apiPrefix: prefix, endpointName: epName, parameters: params)
                    }
                }
            } catch {
                LogManager.record(.warning, category: "Seed-VC", "تعذر فحص \(prefix)/info: \(error.localizedDescription)")
            }
        }

        // Fallback default schema if /info wasn't reachable
        LogManager.record(.warning, category: "Seed-VC", "سيتم استخدام الإعداد الافتراضي لنقطة الاتصال (/gradio_api/call/predict)")
        return SpaceEndpointSchema(apiPrefix: "/gradio_api", endpointName: "predict", parameters: [])
    }

    // MARK: - Upload Local File to Gradio
    private func uploadFile(
        fileURL: URL,
        baseURL: String,
        apiPrefix: String,
        hfToken: String?
    ) async throws -> String {
        guard let uploadURL = URL(string: "\(baseURL)\(apiPrefix)/upload") else {
            throw SeedVCError.invalidURL("\(baseURL)\(apiPrefix)/upload")
        }

        let fileData = try Data(contentsOf: fileURL)
        let boundary = "Boundary-Cutie-\(UUID().uuidString)"
        let fileName = fileURL.lastPathComponent

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"files\"; filename=\"\(fileName)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = authorizedRequest(url: uploadURL, method: "POST", hfToken: hfToken)
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        LogManager.record(.network, category: "Upload", "رفع الملف \(fileName) (\(Formatters.fileSizeString(Int64(fileData.count))))...")

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw SeedVCError.uploadFailed("استجابة غير صالحة من السيرفر")
        }

        guard (200...299).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            LogManager.record(.error, category: "Upload", "فشل الرفع HTTP \(http.statusCode): \(text.prefix(200))")
            throw SeedVCError.uploadFailed("HTTP \(http.statusCode) - \(Self.diagnoseHTTPError(http.statusCode, body: text))")
        }

        if let paths = try? JSONSerialization.jsonObject(with: data) as? [String], let first = paths.first {
            LogManager.record(.success, category: "Upload", "تم رفع الملف بنجاح -> \(first)")
            return first
        }

        throw SeedVCError.uploadFailed("لم يتم العثور على مسار الملف في رد السيرفر")
    }

    // MARK: - Build Payload Matching Space Schema Dynamically
    private func buildPayload(
        schema: SpaceEndpointSchema,
        sourceServerPath: String,
        referenceServerPath: String,
        settings: ConversionSettings
    ) -> [Any] {
        let sourceObj: [String: Any] = [
            "path": sourceServerPath,
            "meta": ["_type": "gradio.FileData"]
        ]
        let refObj: [String: Any] = [
            "path": referenceServerPath,
            "meta": ["_type": "gradio.FileData"]
        ]

        if schema.parameters.isEmpty {
            // Standard Plachta/Seed-VC v1 8-param signature
            return [
                sourceObj,
                refObj,
                settings.diffusionSteps,
                settings.lengthAdjust,
                settings.inferenceCfgRate,
                settings.f0Condition,
                settings.autoF0Adjust,
                settings.pitchShift
            ]
        }

        var args: [Any] = []
        var audioSlotIndex = 0

        for param in schema.parameters {
            let name = (param["parameter_name"] as? String ?? "").lowercased()
            let label = (param["label"] as? String ?? "").lowercased()
            let comp = (param["component"] as? String ?? "").lowercased()
            let defaultVal = param["parameter_default"]

            if comp.contains("audio") {
                if name.contains("target") || name.contains("ref") || label.contains("reference") || label.contains("target") {
                    args.append(refObj)
                } else if name.contains("source") || name.contains("src") || label.contains("source") {
                    args.append(sourceObj)
                } else {
                    args.append(audioSlotIndex == 0 ? sourceObj : refObj)
                }
                audioSlotIndex += 1
            } else if name.contains("diffusion") || name.contains("steps") || label.contains("diffusion") {
                args.append(settings.diffusionSteps)
            } else if name.contains("length") || label.contains("length") {
                args.append(settings.lengthAdjust)
            } else if name.contains("similarity_cfg") || name.contains("inference_cfg") || name.contains("cfg") {
                args.append(settings.inferenceCfgRate)
            } else if name.contains("auto_f0") || label.contains("auto f0") {
                args.append(settings.autoF0Adjust)
            } else if name.contains("f0") || label.contains("f0") || label.contains("singing") {
                args.append(settings.f0Condition)
            } else if name.contains("pitch") || name.contains("semitone") || label.contains("pitch") {
                args.append(settings.pitchShift)
            } else if let def = defaultVal, !(def is NSNull) {
                args.append(def)
            } else {
                // Safe type fallback
                let pyType = (param["python_type"] as? [String: Any])?["type"] as? String ?? ""
                if pyType.contains("bool") { args.append(false) }
                else if pyType.contains("int") { args.append(0) }
                else if pyType.contains("float") { args.append(0.7) }
                else { args.append("") }
            }
        }

        LogManager.record(.info, category: "Seed-VC", "تم بناء الطلب بـ \(args.count) معامل (الخطوات: \(settings.diffusionSteps), CFG: \(settings.inferenceCfgRate), Pitch: \(settings.pitchShift))")
        return args
    }

    // MARK: - Main Voice Conversion Pipeline
    func convertVoice(
        sourceAudioURL: URL,
        referenceAudioURL: URL,
        settings: ConversionSettings,
        spaceURL rawSpaceURL: String,
        preferredEndpoint: String,
        hfToken: String?,
        onStageChange: @escaping @Sendable (ConversionStage) -> Void
    ) async throws -> URL {
        let baseURL = try normalizedBaseURL(rawSpaceURL)

        // 1. Discover schema
        onStageChange(.preparing("جاري فحص اتصال خادم Seed-VC..."))
        let schema = try await discoverSchema(spaceURL: baseURL, preferredEndpoint: preferredEndpoint, hfToken: hfToken)

        // 2. Upload both files
        onStageChange(.uploading(0.1))
        let srcServerPath = try await uploadFile(fileURL: sourceAudioURL, baseURL: baseURL, apiPrefix: schema.apiPrefix, hfToken: hfToken)
        onStageChange(.uploading(0.6))
        let refServerPath = try await uploadFile(fileURL: referenceAudioURL, baseURL: baseURL, apiPrefix: schema.apiPrefix, hfToken: hfToken)
        onStageChange(.uploading(1.0))

        // 3. Initiate Gradio async call
        guard let callURL = URL(string: "\(baseURL)\(schema.apiPrefix)/call/\(schema.endpointName)") else {
            throw SeedVCError.invalidURL("\(baseURL)\(schema.apiPrefix)/call/\(schema.endpointName)")
        }

        let payloadArgs = buildPayload(
            schema: schema,
            sourceServerPath: srcServerPath,
            referenceServerPath: refServerPath,
            settings: settings
        )

        var callReq = authorizedRequest(url: callURL, method: "POST", hfToken: hfToken)
        callReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        callReq.httpBody = try JSONSerialization.data(withJSONObject: ["data": payloadArgs])

        onStageChange(.queued("جاري إرسال الطلب إلى طابور المعالجة..."))
        LogManager.record(.network, category: "Seed-VC", "POST \(callURL.absoluteString)")

        let (callData, callResp) = try await session.data(for: callReq)
        guard let callHTTP = callResp as? HTTPURLResponse else {
            throw SeedVCError.callFailed("استجابة غير صالحة")
        }

        guard (200...299).contains(callHTTP.statusCode) else {
            let body = String(data: callData, encoding: .utf8) ?? ""
            LogManager.record(.error, category: "Seed-VC", "فشل بدء المهمة HTTP \(callHTTP.statusCode): \(body.prefix(300))")
            throw SeedVCError.callFailed(Self.diagnoseHTTPError(callHTTP.statusCode, body: body))
        }

        guard let callJSON = try? JSONSerialization.jsonObject(with: callData) as? [String: Any],
              let eventId = callJSON["event_id"] as? String else {
            let rawText = String(data: callData, encoding: .utf8) ?? ""
            throw SeedVCError.callFailed("لم يُرجع السيرفر event_id: \(rawText.prefix(150))")
        }

        LogManager.record(.success, category: "Seed-VC", "تم قبول الطلب | Event ID: \(eventId)")

        // 4. Listen to Server-Sent Events (SSE)
        guard let sseURL = URL(string: "\(baseURL)\(schema.apiPrefix)/call/\(schema.endpointName)/\(eventId)") else {
            throw SeedVCError.invalidURL("SSE URL")
        }

        var sseReq = authorizedRequest(url: sseURL, method: "GET", hfToken: hfToken)
        sseReq.setValue("text/event-stream", forHTTPHeaderField: "Accept")

        LogManager.record(.network, category: "Seed-VC", "متابعة البث المباشر SSE للنتيجة...")
        onStageChange(.queued("في طابور Hugging Face — يرجى الانتظار قليلاً..."))

        let (asyncBytes, sseResp) = try await session.bytes(for: sseReq)
        if let http = sseResp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SeedVCError.serverError(Self.diagnoseHTTPError(http.statusCode, body: ""))
        }

        var currentEvent = ""
        var finalAudioURLString: String?
        var generatingCount = 0

        for try await line in asyncBytes.lines {
            try Task.checkCancellation()

            if line.hasPrefix("event:") {
                currentEvent = line.replacingOccurrences(of: "event:", with: "").trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("data:") {
                let dataStr = line.replacingOccurrences(of: "data:", with: "").trimmingCharacters(in: .whitespaces)

                switch currentEvent {
                case "generating":
                    generatingCount += 1
                    onStageChange(.processing("جاري استنساخ الصوت والنبرة... (دفعة \(generatingCount))"))
                    if let extracted = extractAudioURL(fromDataJSON: dataStr, baseURL: baseURL, apiPrefix: schema.apiPrefix) {
                        finalAudioURLString = extracted
                    }

                case "complete":
                    LogManager.record(.success, category: "Seed-VC", "اكتملت المعالجة على السيرفر!")
                    if let extracted = extractAudioURL(fromDataJSON: dataStr, baseURL: baseURL, apiPrefix: schema.apiPrefix) {
                        finalAudioURLString = extracted
                    }

                case "error":
                    LogManager.record(.error, category: "Seed-VC", "خطأ من السيرفر: \(dataStr)")
                    throw SeedVCError.serverError(Self.translateGradioError(dataStr))

                case "heartbeat":
                    onStageChange(.queued("السيرفر مشغول حالياً... لا يزال الطلب قيد الانتظار"))

                default:
                    break
                }
            }
        }

        guard let audioRemoteStr = finalAudioURLString, let audioRemoteURL = URL(string: audioRemoteStr) else {
            throw SeedVCError.noOutputAudio
        }

        // 5. Download output audio file
        onStageChange(.downloading)
        LogManager.record(.network, category: "Download", "جاري تحميل الصوت الناتج من: \(audioRemoteURL.lastPathComponent)")

        let dlReq = authorizedRequest(url: audioRemoteURL, method: "GET", hfToken: hfToken)
        let (downloadedData, dlResp) = try await session.data(for: dlReq)
        guard let dlHTTP = dlResp as? HTTPURLResponse, (200...299).contains(dlHTTP.statusCode) else {
            throw SeedVCError.downloadFailed("تعذر تنزيل الملف من الخادم")
        }

        let ext = audioRemoteURL.pathExtension.isEmpty ? "wav" : audioRemoteURL.pathExtension.lowercased()
        let tempOut = FileManager.default.temporaryDirectory
            .appendingPathComponent("CutieTemp", isDirectory: true)
            .appendingPathComponent("seedvc_raw_\(UUID().uuidString.prefix(8)).\(ext)")
        try? FileManager.default.createDirectory(at: tempOut.deletingLastPathComponent(), withIntermediateDirectories: true)
        try downloadedData.write(to: tempOut)

        LogManager.record(.success, category: "Download", "تم تنزيل الملف الخام بنجاح (\(Formatters.fileSizeString(Int64(downloadedData.count))))")
        return tempOut
    }

    // MARK: - Extract Audio URL from Gradio Response Array
    private func extractAudioURL(fromDataJSON dataStr: String, baseURL: String, apiPrefix: String) -> String? {
        guard let raw = dataStr.data(using: .utf8),
              let array = try? JSONSerialization.jsonObject(with: raw) as? [Any] else {
            return nil
        }

        // Seed-VC returns [stream_audio, full_audio]. Iterating in reverse picks the full output first!
        for item in array.reversed() {
            if let dict = item as? [String: Any] {
                if let urlStr = dict["url"] as? String, !urlStr.isEmpty {
                    if urlStr.hasPrefix("http") { return urlStr }
                    return "\(baseURL)\(urlStr.hasPrefix("/") ? "" : "/")\(urlStr)"
                }
                if let pathStr = dict["path"] as? String, !pathStr.isEmpty {
                    return "\(baseURL)\(apiPrefix)/file=\(pathStr)"
                }
            } else if let str = item as? String, !str.isEmpty {
                if str.hasPrefix("http") { return str }
                if str.contains("/") { return "\(baseURL)\(apiPrefix)/file=\(str)" }
            }
        }
        return nil
    }

    // MARK: - Friendly Arabic Diagnostics
    private static func diagnoseHTTPError(_ status: Int, body: String) -> String {
        switch status {
        case 401, 403:
            return "غير مصرح — إذا كانت المساحة خاصة أضف Hugging Face Token في الإعدادات."
        case 404:
            return "المساحة غير موجودة أو تغير اسم نقطة الاتصال، تحقق من رابط Space URL في الإعدادات."
        case 429:
            return "تم تجاوز الحد المجاني المؤقت (ZeroGPU Quota)، انتظر قليلاً أو أضف HF Token مجاني في الإعدادات."
        case 502, 503, 504:
            return "المساحة على Hugging Face نائمة أو قيد إعادة التشغيل، حاول مرة أخرى بعد 20 ثانية."
        default:
            return body.isEmpty ? "رمز الخطأ HTTP \(status)" : String(body.prefix(160))
        }
    }

    private static func translateGradioError(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("quota") || lower.contains("zerogpu") {
            return "انتهت حصة ZeroGPU المؤقتة لهذا الـ IP. أضف حساب Hugging Face Token مجاني من الإعدادات أو انتظر قليلاً."
        }
        if lower.contains("null") || raw == "null" {
            return "حدث خطأ داخلي في المساحة (قد يكون الصوت قصيراً جداً أو صامتاً أو المساحة مزدحمة)."
        }
        return String(raw.prefix(200))
    }
}
