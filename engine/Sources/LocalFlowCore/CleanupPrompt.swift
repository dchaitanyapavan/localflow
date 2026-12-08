import Foundation

/// The system prompt the cleanup model was trained with. It must stay byte-for-byte identical to
/// `CLEANUP_SYSTEM_PROMPT` in scripts/prompts.py; `make test` compares the two.
public enum CleanupPrompt {
    public static let version = 1

    public static let text: String = {
        guard let url = Bundle.module.url(forResource: "cleanup_prompt.v1", withExtension: "txt"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { fatalError("cleanup_prompt.v1.txt is missing from the LocalFlowCore bundle") }
        return text
    }()
}
