import Foundation
import MurmurCore

// Try Murmur's cleanup without a microphone:
//   swift run murmur-clean --style casual "um so let's meet tuesday no wait wednesday"
//   echo "first milk second eggs third bread" | swift run murmur-clean
var args = Array(CommandLine.arguments.dropFirst())
var style = WritingStyle.standard
var terms: [String] = []
var texts: [String] = []
while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "--style", "-s":
        guard let v = args.first, let s = WritingStyle(rawValue: v) else {
            FileHandle.standardError.write("styles: casual, standard, formal, code\n".data(using: .utf8)!)
            exit(2)
        }
        args.removeFirst(); style = s
    case "--term", "-t":
        if let v = args.first { terms.append(v); args.removeFirst() }
    case "-h", "--help":
        print("usage: murmur-clean [--style casual|standard|formal|code] [--term Name ...] [text]")
        exit(0)
    default:
        texts.append(a)
    }
}
if texts.isEmpty {
    while let line = readLine() { texts.append(line) }
} else {
    texts = [texts.joined(separator: " ")]
}
let pipeline = DictationPipeline(vocabulary: Vocabulary(terms: terms))
for t in texts where !t.isEmpty {
    let r = pipeline.process(t, style: style)
    print(r.text + (r.pressEnter ? "  ⏎" : ""))
    if texts.count > 1 { print("---") }
}
