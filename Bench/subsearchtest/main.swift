import AppKit
// The OpenSubtitles client against a stand-in server: no network, no real key, no Keychain (FFWD has no account option).
//   Bench/build-harness.sh subsearchtest && Bench/subsearchtest/subsearchtest out-dir
NSApplication.shared.setActivationPolicy(.prohibited)
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory() + "subsearchtest")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
var failed = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "FAIL ", what); if !ok { failed += 1 } }
func until(_ s: Double, _ f: () -> Bool) -> Bool { let end = Date().addingTimeInterval(s); while !f() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }; return f() }
func run<T>(_ f: @escaping () async throws -> T) -> Result<T, Error>? {
    var r: Result<T, Error>?
    Task { do { r = .success(try await f()) } catch { r = .failure(error) } }
    _ = until(10) { r != nil }; return r
}

final class Stub: URLProtocol {
    static var seen: [URLRequest] = []
    static var downloadStatus = 200            // what /download answers
    static var errorBody = ""                 // the body of a /download that isn't 200
    override class func canInit(with r: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        var r = request
        if r.httpBody == nil, let s = r.httpBodyStream { s.open(); var d = Data(); var b = [UInt8](repeating: 0, count: 4096); while s.hasBytesAvailable { let n = s.read(&b, maxLength: 4096); if n <= 0 { break }; d.append(b, count: n) }; r.httpBody = d }
        Stub.seen.append(r)
        let path = r.url!.path
        var code = 200, body: String
        if path.hasSuffix("/subtitles") {
            body = #"{"data":[{"attributes":{"language":"en","download_count":5,"release":"Plain","files":[{"file_id":11}]}},{"attributes":{"language":"fr","download_count":2,"release":"Exact","moviehash_match":true,"files":[{"file_id":22}]}},{"attributes":{"language":"de"}}]}"#
        } else if path.hasSuffix("/download") { code = Stub.downloadStatus; body = code == 200 ? #"{"link":"https://dl.example/x.srt","file_name":"x.srt","remaining":3}"# : Stub.errorBody }
        else { body = "1\n00:00:01,000 --> 00:00:02,000\nHello\n" }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: r.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [Stub.self]
OpenSubtitles.session = URLSession(configuration: cfg)

check(!OpenSubtitles.enabled, "a build with no key has online subtitles switched off")
check(!ShortcutAction.listed.contains(.searchSubtitles), "and no Search Online Subtitles row in Settings")
if case .failure(let e)? = run({ try await OpenSubtitles.search(query: "x", language: "", hash: nil) }) { check(e is OpenSubtitles.Failure && Stub.seen.isEmpty, "search without a key sends nothing") } else { check(false, "search without a key fails") }

OpenSubtitles.keyOverride = "KEY"
check(OpenSubtitles.enabled && ShortcutAction.listed.contains(.searchSubtitles), "with FFWD's key the feature and its Settings row are on")
check(Shortcuts.defaults.contains { $0.action == .searchSubtitles && $0.key == "d" }, "the default table has it on ⇧⌘D")

// the movie hash over a made-up 200000-byte file (reference value computed independently in Python)
let hf = out.appendingPathComponent("hash.bin")
try? Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 * 7 + 3) }).write(to: hf)
check(OpenSubtitles.movieHash(hf) == "60a0df1f5fa2cd40", "the OpenSubtitles hash matches the reference (\(OpenSubtitles.movieHash(hf) ?? "nil"))")
check(OpenSubtitles.queryFor(URL(fileURLWithPath: "/x/My.Film_2019.1080p.mkv")) == "My Film 2019 1080p", "the search words come from the file name")

let hits = (try? run({ try await OpenSubtitles.search(query: "My Film", language: "en", hash: "abc") })?.get()) ?? []
check(hits.count == 2 && hits[0].release == "Exact" && hits[0].hashMatch, "search parses the hits, exact release first (\(hits.map(\.release)))")
let s = Stub.seen.last { $0.url!.path.hasSuffix("/subtitles") }
check(s?.value(forHTTPHeaderField: "Api-Key") == "KEY" && s?.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("FFWD v") == true && s?.value(forHTTPHeaderField: "Authorization") == nil,
      "the search carries FFWD's key and user agent, no account")
check(s?.url?.query == "languages=en&moviehash=abc&query=my+film", "the query is sorted, lower case, + for spaces (\(s?.url?.query ?? "nil"))")
_ = try? run({ try await OpenSubtitles.search(query: "Amélie & Co", language: "pt-BR", hash: nil) })?.get()
let s2 = Stub.seen.last { $0.url!.path.hasSuffix("/subtitles") }
check(s2?.url?.query == "languages=pt-br&query=am%C3%A9lie+%26+co", "an accented title and & are escaped (\(s2?.url?.query ?? "nil"))")

// a download: FFWD's key alone, never an account
Stub.seen = []
let anon = try? run({ try await OpenSubtitles.download(hits[0]) })?.get()
check(anon.flatMap { String(data: $0.data, encoding: .utf8) }?.contains("Hello") == true && anon?.remaining == 3, "a download works and reports what is left (\(String(describing: anon?.remaining)))")
check(!Stub.seen.contains { $0.url!.path.hasSuffix("/login") }, "and never logs in")
let dl0 = Stub.seen.first { $0.url!.path.hasSuffix("/download") }
check(dl0?.value(forHTTPHeaderField: "Authorization") == nil && dl0?.value(forHTTPHeaderField: "Api-Key") == "KEY", "it carries the key and no token")
check((dl0?.httpBody).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["file_id"] as? Int == 22, "and the file id of the hit asked for (the exact match)")
check(Stub.seen.contains { $0.url!.host == "dl.example" && $0.value(forHTTPHeaderField: "Api-Key") == nil }, "the key isn't sent to the file host")
Stub.downloadStatus = 406
if case .failure(let e)? = run({ try await OpenSubtitles.download(hits[0]) }), case OpenSubtitles.Failure.quota = e { check(!e.localizedDescription.contains("Settings") && !e.localizedDescription.contains("account"), "used up: says more tomorrow, no account (\(e.localizedDescription))") } else { check(false, "406 is the used-up message") }
Stub.downloadStatus = 401
if case .failure(let e)? = run({ try await OpenSubtitles.download(hits[0]) }), case OpenSubtitles.Failure.refused = e { check(!e.localizedDescription.contains("account"), "401: turned down, no account asked for (\(e.localizedDescription))") } else { check(false, "401 is the turned-down message") }
Stub.downloadStatus = 400; Stub.errorBody = #"{"message":"Invalid file_id"}"#
if case .failure(let e)? = run({ try await OpenSubtitles.download(hits[0]) }) { check(e.localizedDescription == "OpenSubtitles: Invalid file_id", "another error shows OpenSubtitles' own reason (\(e.localizedDescription))") } else { check(false, "400 fails") }
Stub.errorBody = "not json"
if case .failure(let e)? = run({ try await OpenSubtitles.download(hits[0]) }) { check(e.localizedDescription.contains("400"), "and the number when it gives none (\(e.localizedDescription))") } else { check(false, "400 fails") }
Stub.downloadStatus = 200
check(!(try! String(contentsOfFile: "Player/OpenSubtitles.swift", encoding: .utf8)).contains("SecItem"), "the client never touches the Keychain")

let dest = OpenSubtitles.destination(for: out.appendingPathComponent("Film.mkv"), language: "fr")
check(dest.lastPathComponent == "Film.fr.srt", "the subtitle is saved beside the video as Film.fr.srt")
check(OpenSubtitles.destination(for: out.appendingPathComponent("Film.mkv"), language: "../x").lastPathComponent == "Film.srt", "a language that isn't one leaves the name alone")

try? FileManager.default.removeItem(at: hf)
print(failed == 0 ? "ALL OK" : "\(failed) FAILED")
exit(failed == 0 ? 0 : 1)
