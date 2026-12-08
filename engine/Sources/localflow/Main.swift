import ArgumentParser
import LocalFlowCore

@main
struct LocalFlow: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "localflow",
        abstract: "Fully local dictation engine: speech to clean text.",
        subcommands: [Clean.self, Bench.self, Transcribe.self, Run.self, Listen.self])
}
