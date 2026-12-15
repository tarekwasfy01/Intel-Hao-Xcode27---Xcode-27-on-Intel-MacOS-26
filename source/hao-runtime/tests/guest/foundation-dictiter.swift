import Foundation

let dictionary: NSDictionary = ["alpha": 42, "beta": "hello"]
var iterator = dictionary.makeIterator()
var entries: [String] = []
while let (key, value) = iterator.next() {
    entries.append("\(key)=\(value)")
}
print(entries.sorted().joined(separator: ","))
