import Foundation

enum JSON: Sendable {
  case object([String: JSON])
  case array([JSON])
  case string(String)
  case number(Double)
  case bool(Bool)
  case null
  init(_ value: Any) {
    switch value {
    case let v as [String: Any]: self = .object(v.mapValues(JSON.init))
    case let v as [Any]: self = .array(v.map(JSON.init))
    case let v as String: self = .string(v)
    case let v as NSNumber:
      self = CFGetTypeID(v) == CFBooleanGetTypeID() ? .bool(v.boolValue) : .number(v.doubleValue)
    default: self = .null
    }
  }
  subscript(_ key: String) -> JSON? { if case .object(let o) = self { o[key] } else { nil } }
  var object: [String: JSON]? { if case .object(let o) = self { o } else { nil } }
  var array: [JSON]? { if case .array(let a) = self { a } else { nil } }
  var string: String? { if case .string(let s) = self { s } else { nil } }
  func values(named key: String) -> [JSON] {
    var found: [JSON] = []
    appendValues(named: key, to: &found)
    return found
  }
  private func appendValues(named key: String, to found: inout [JSON]) {
    if case .object(let o) = self {
      for (k, v) in o {
        if k == key { found.append(v) }
        v.appendValues(named: key, to: &found)
      }
    }
    if case .array(let a) = self { for v in a { v.appendValues(named: key, to: &found) } }
  }
  func firstString(named key: String) -> String? {
    if case .object(let o) = self {
      for (k, v) in o {
        if k == key, let value = v.string { return value }
        if let value = v.firstString(named: key) { return value }
      }
    }
    if case .array(let a) = self {
      for v in a { if let value = v.firstString(named: key) { return value } }
    }
    return nil
  }
  func text() -> String? {
    if let simple = self["simpleText"]?.string { return simple }
    return self["runs"]?.array?.compactMap { $0["text"]?.string }.joined()
  }
}
